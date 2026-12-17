/* 예약 처리 완료 상태와 예약번호를 관리하고 DB에 저장할 결과 데이터를 생성하는 DTO */
package com.airorca.dto;

import java.util.Map;

/**
 * ============================================================ Air Orca -
 * Reservation Result DTO
 * ============================================================
 *
 * 역할: - 예약 확정, 좌석 충돌 및 최종 실패 결과 관리 - booking_request.status와 reservation_id 갱신에
 * 필요한 값 제공 - booking_request 및 operation_log의 result_data 생성
 *
 * 구현 정책: - Java 21 record를 사용하여 불변 객체 구성 - 기존 HandlePayment의 결과 필드명 및 오류 코드 유지
 * - PENDING은 처리 대기 상태이므로 최종 결과에서 제외 - HTTP 응답 생성 및 DB 접근은 수행하지 않음
 */
public record ReservationResult(
        // 예약 요청 식별자
        String requestId,
        // Worker의 최종 처리 상태
        Status status,
        // 확정된 예약 ID (실패 시 NULL)
        Long reservationId,
        // 고객에게 제공할 6자리 예약번호 (실패 시 NULL)
        String pnr
        ) {

    // ========================================================
    // 1. 예약 처리 완료 상태 정의
    // ========================================================
    // 기존 booking_request.status ENUM 중 최종 상태만 사용한다.
    public enum Status {
        CONFIRMED,
        SEAT_CONFLICT,
        FAILED
    }

    // ========================================================
    // 2. 결과 객체 유효성 검증
    // ========================================================
    public ReservationResult {

        // 기존 request_id 컬럼의 길이 및 필수값 제한 적용
        if (requestId == null || requestId.isBlank()
                || requestId.codePointCount(0, requestId.length()) > 64
                || requestId.indexOf('\0') >= 0) {

            throw new IllegalArgumentException(
                    "Invalid request ID."
            );
        }

        // 처리 상태는 반드시 존재해야 한다.
        if (status == null) {

            throw new IllegalArgumentException(
                    "Result status is required."
            );
        }

        if (status == Status.CONFIRMED) {

            // 확정 결과에는 실제 DB에서 생성된 양의 예약 ID가 필요하다.
            if (reservationId == null || reservationId <= 0) {

                throw new IllegalArgumentException(
                        "Invalid reservation ID."
                );
            }

            // 예약번호는 Worker의 생성 정책에 따라
            // 영문 대문자와 숫자 6자리로 구성한다.
            if (pnr == null || !pnr.matches("[A-Z0-9]{6}")) {

                throw new IllegalArgumentException(
                        "Invalid PNR."
                );
            }

        } else {

            // 실패 결과에 예약 ID 또는 PNR이 포함되는 것을 방지한다.
            if (reservationId != null || pnr != null) {

                throw new IllegalArgumentException(
                        "Failed result must not contain reservation information."
                );
            }
        }
    }

    // ========================================================
    // 3. 상태별 결과 생성 메서드
    // ========================================================
    /**
     * 예약 확정 결과를 생성한다. 실제 확정 여부는 DB Commit으로 결정된다.
     */
    public static ReservationResult confirmed(
            String requestId, long reservationId, String pnr) {

        return new ReservationResult(
                requestId,
                Status.CONFIRMED,
                reservationId,
                pnr
        );
    }

    /**
     * 판매 차단, 미등록 또는 이미 배정된 좌석의 충돌 결과를 생성한다.
     */
    public static ReservationResult seatConflict(
            String requestId) {

        return new ReservationResult(
                requestId,
                Status.SEAT_CONFLICT,
                null,
                null
        );
    }

    /**
     * 재시도할 필요가 없는 최종 업무 실패 결과를 생성한다.
     */
    public static ReservationResult failed(
            String requestId) {

        return new ReservationResult(
                requestId,
                Status.FAILED,
                null,
                null
        );
    }

    // ========================================================
    // 4. DB 저장용 결과 데이터 생성
    // ========================================================
    /**
     * 기존 HandlePayment의 상태별 응답 구조와 동일한 Map을 생성한다.
     *
     * Common Layer의 JsonUtils는 NULL 필드도 직렬화하므로, record 자체 대신 상태별 필드만 포함하는 Map을
     * 반환한다.
     *
     * Repository에서 다음과 같이 JSON 문자열로 변환한다.
     *
     * JsonUtils.toJson(result.toResultData())
     *
     * @return DB result_data에 저장할 불변 Map
     */
    public Map<String, Object> toResultData() {

        return switch (status) {

            // 확정된 예약에만 예약 ID와 PNR을 포함한다.
            case CONFIRMED ->
                Map.of(
                "request_id", requestId,
                "status", status.name(),
                "reservation_id", reservationId,
                "pnr", pnr
                );

            // 기존 HandlePayment의 좌석 충돌 오류 코드 및 메시지 유지
            case SEAT_CONFLICT ->
                Map.of(
                "request_id", requestId,
                "status", status.name(),
                "error", Map.of(
                "code", "SEAT_CONFLICT",
                "message", "이미 예약되었거나 선택할 수 없는 좌석입니다."
                )
                );

            // 내부 SQL 오류나 개인정보를 결과 데이터에 포함하지 않는다.
            case FAILED ->
                Map.of(
                "request_id", requestId,
                "status", status.name(),
                "error", Map.of(
                "code", "RESERVATION_FAILED",
                "message", "예약 처리에 실패했습니다."
                )
                );
        };
    }
}
