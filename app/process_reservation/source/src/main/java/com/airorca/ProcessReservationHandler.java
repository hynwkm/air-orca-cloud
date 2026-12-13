/* SQS 예약 메시지를 검증하고 예약 처리 Service 호출 및 재시도를 제어하는 Lambda Handler */

package com.airorca;

import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationRequest;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.SQSEvent;

import java.sql.SQLException;
import java.util.Objects;
import java.util.TreeSet;

/**
 * ============================================================
 * Air Orca - Process Reservation Handler
 * ============================================================
 *
 * 역할:
 * - SQS 이벤트 수신 및 예약 메시지 JSON 역직렬화
 * - 기존 Common Layer의 예약 DTO 및 요청 해시 검증 기능 재사용
 * - ReservationService 호출 및 SQS 정상 종료 / 재시도 제어
 *
 * 구현 정책:
 * - Terraform의 SQS Batch Size = 1 설정 유지
 * - HTTP 응답 및 직접적인 SQS 메시지 삭제는 수행하지 않음
 * - 최종 DB 상태 저장 또는 기존 처리 완료 확인 후 정상 종료
 * - 입력 오류 및 시스템 오류는 예외를 발생시켜 재시도 / DLQ 처리
 * - 개인정보, 원본 메시지, 내부 예외 원문을 로그에 기록하지 않음
 */
public final class ProcessReservationHandler
        implements RequestHandler<SQSEvent, Void> {

    // ========================================================
    // 1. 예약 처리 Service 설정
    // ========================================================

    // DB passenger_ref의 SMALLINT UNSIGNED 최대값
    private static final int MAX_PASSENGER_REF = 65535;

    // 테스트에서 실제 DB에 연결하지 않고 Service 호출을 검증할 수 있다.
    @FunctionalInterface
    interface ReservationProcessor {
        void process(ReservationRequest request) throws SQLException;
    }

    private final ReservationProcessor processor;

    // AWS Lambda 런타임에서 사용하는 기본 생성자
    public ProcessReservationHandler() {
        this(new ReservationService()::process);
    }

    // 테스트용 처리 함수 주입 (기존 Service 클래스 변경 없음)
    ProcessReservationHandler(ReservationProcessor processor) {
        this.processor = Objects.requireNonNull(processor, "processor");
    }


    // ========================================================
    // 2. SQS 이벤트 수신 및 처리
    // ========================================================

    @Override
    public Void handleRequest(SQSEvent event, Context context) {

        // 실제 Event Source Mapping에서는 메시지 한 건이 전달된다.
        // 비정상적인 빈 이벤트는 성공으로 처리하지 않는다.
        if (event == null || event.getRecords() == null
                || event.getRecords().isEmpty()) {

            throw failure(context, "INVALID_SQS_EVENT");
        }

        // 여러 레코드가 전달되더라도 순서대로 처리한다.
        // FIFO 순서 유지를 위해 첫 실패에서 중단하고 예외를 전달한다.
        for (SQSEvent.SQSMessage message : event.getRecords()) {

            ReservationRequest request = readRequest(message, context);

            try {

                // Service가 예약 상태를 Commit하거나 기존 최종 상태를 확인한다.
                processor.process(request);

            } catch (SQLException | RuntimeException processingFailure) {

                // DB 연결 오류, Deadlock, Lock Timeout 등은 SQS 재시도 대상이다.
                // 원본 예외를 cause로 연결하지 않아 Lambda 오류 로그에
                // SQL 및 개인정보가 자동 출력되는 것을 방지한다.
                throw failure(context, "RESERVATION_PROCESSING_ERROR");
            }

            // 정상 종료는 예약 확정만을 의미하지 않는다.
            // SEAT_CONFLICT, FAILED 및 기존 처리 완료 요청도 포함한다.
            log(context, "RESERVATION_PROCESSING_COMPLETED");
        }

        // 정상 반환 시 Event Source Mapping이 메시지를 삭제한다.
        // ApiResponse 또는 SQS SDK DeleteMessage는 사용하지 않는다.
        return null;
    }


    // ========================================================
    // 3. SQS 메시지 역직렬화 및 입력값 검증
    // ========================================================

    private ReservationRequest readRequest(
            SQSEvent.SQSMessage message, Context context) {

        if (message == null || message.getBody() == null
                || message.getBody().isBlank()) {

            throw failure(context, "INVALID_MESSAGE_BODY");
        }

        ReservationRequest request;

        try {

            // CreateReservation이 생성한 snake_case JSON을 공통 DTO로 변환한다.
            // DTO 생성자가 구간 수, 승객 수, 중복 배정 등을 기본 검증한다.
            request = JsonUtils.fromJson(
                message.getBody(), ReservationRequest.class
            );

            // DB 범위 및 기존 Producer 규칙에 대한 방어적 검증을 수행한다.
            validateRequest(request);

        } catch (RuntimeException invalidInput) {

            // 역직렬화 예외에는 원본 JSON 일부가 포함될 수 있다.
            // 외부로는 고정 오류 코드만 전달한다.
            throw failure(context, "INVALID_RESERVATION_REQUEST");
        }

        // 메시지의 해시를 그대로 신뢰하거나 새 해시로 교체하지 않는다.
        boolean validHash;

        try {

            validHash = RequestHashUtils.verifyHash(
                request, request.requestHash()
            );

        } catch (RuntimeException hashFailure) {

            throw failure(context, "REQUEST_HASH_VERIFICATION_ERROR");
        }

        if (!validHash) {

            throw failure(context, "REQUEST_HASH_MISMATCH");
        }

        // 메시지 해시 검증은 인증을 대체하지 않는다.
        // Repository에서 사전 등록된 사용자, 요청 ID 및 DB 해시를 다시 비교한다.
        return request;
    }


    // ========================================================
    // 4. DB 저장 범위 및 입력값 추가 검증
    // ========================================================

    private static void validateRequest(ReservationRequest request) {

        // 공통 DTO는 최초 해시 생성 시 NULL을 허용하지만,
        // Worker에서 수신하는 메시지는 반드시 해시가 존재해야 한다.
        if (request == null || request.schemaVersion() != 1
                || request.requestHash() == null
                || !request.requestHash().matches("[0-9a-f]{64}")) {

            throw new IllegalArgumentException("Invalid reservation metadata.");
        }

        // FIFO 식별자 생성 시 구분 문자로 사용되는 NUL은 입력에서 제외한다.
        validateNoNul(request.requestId());
        validateNoNul(request.cognitoSub());

        for (var passenger : request.passengers()) {

            // 이전 Common Layer 버전에서도 DB 범위 초과를 방지한다.
            validatePassengerRef(passenger.passengerRef());
            validateNoNul(passenger.familyName());
            validateNoNul(passenger.givenName());
        }

        for (var leg : request.legs()) {

            // 기존 CreateReservation의 대소문자 비구분 중복 좌석 검증을 유지한다.
            var seats = new TreeSet<String>(String.CASE_INSENSITIVE_ORDER);

            for (var assignment : leg.assignments()) {

                validatePassengerRef(assignment.passengerRef());
                validateNoNul(assignment.seatNo());

                if (!seats.add(assignment.seatNo())) {

                    throw new IllegalArgumentException("Duplicate seat assignment.");
                }
            }
        }
    }

    private static void validatePassengerRef(int passengerRef) {

        if (passengerRef < 1 || passengerRef > MAX_PASSENGER_REF) {

            throw new IllegalArgumentException("Invalid passenger reference.");
        }
    }

    private static void validateNoNul(String value) {

        if (value == null || value.indexOf('\0') >= 0) {

            throw new IllegalArgumentException("Invalid text field.");
        }
    }


    // ========================================================
    // 5. 안전한 오류 전달 및 로그 기록
    // ========================================================

    private static IllegalStateException failure(Context context, String code) {

        log(context, code);

        // Lambda가 실패로 판단하도록 예외를 반환한다.
        // 호출부에서 throw하며 원본 메시지 또는 원본 예외는 포함하지 않는다.
        return new IllegalStateException(code);
    }

    private static void log(Context context, String code) {

        // 로컬 테스트에서 Context가 NULL이어도 동작하도록 한다.
        if (context != null && context.getLogger() != null) {

            // 사용자 식별자, 승객 이름, PNR, 토큰, SQL 오류는 기록하지 않는다.
            context.getLogger().log(code + "\n");
        }
    }
}