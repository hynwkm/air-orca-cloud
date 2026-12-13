/* 결제 Lambda가 보낸 예약 요청을 검증하고 SQS FIFO 큐에 전달하는 Lambda */
package com.airorca;

import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationRequest;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestStreamHandler;
import software.amazon.awssdk.retries.StandardRetryStrategy;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;
import software.amazon.awssdk.services.sqs.model.SendMessageResponse;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Duration;
import java.util.HashSet;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.TreeSet;
import java.util.function.Function;
import java.util.regex.Pattern;

import static java.nio.charset.StandardCharsets.UTF_8;

/**
 * ============================================================
 * Air Orca - Create Reservation Handler
 * ============================================================
 *
 * 역할
 * - 승객과 구간별 좌석 배정을 확인하고 예약 내용으로 해시를 다시 계산해 비교한다.
 * - SQS 전송에 성공하면 결제 Lambda에 ACCEPTED와 메시지 ID를 돌려준다.
 *
 * 구현 정책
 * - 접수 단계에서는 좌석을 확정하지 않는다. 예약 처리 Lambda가 큐에서 요청을 읽어 확정한다.
 */
public class CreateReservationHandler implements RequestStreamHandler {
    // ========================================================
    // 1. 요청 해시 형식과 SQS 전송 설정
    // ========================================================

    private static final Pattern HASH_HEX = Pattern.compile("[0-9a-f]{64}");

    private final String queueUrl;
    private final Function<SendMessageRequest, SendMessageResponse> sendMessage;

    public CreateReservationHandler() {
        this(System.getenv("SQS_QUEUE_URL"), request -> SqsHolder.CLIENT.sendMessage(request));
    }

    // 테스트에서는 실제 큐에 접근하지 않고 전송할 메시지와 응답만 확인한다.
    CreateReservationHandler(String queueUrl, Function<SendMessageRequest, SendMessageResponse> sendMessage) {
        this.queueUrl = queueUrl;
        this.sendMessage = sendMessage;
    }

    // 실행 환경마다 클라이언트를 재사용하고 Lambda 제한 시간(10초) 안에 재시도를 마친다.
    private static class SqsHolder {
        private static final SqsClient CLIENT = SqsClient.builder()
                .overrideConfiguration(
                        config -> config.retryStrategy(StandardRetryStrategy.builder().maxAttempts(2).build())
                                .apiCallAttemptTimeout(Duration.ofSeconds(2)).apiCallTimeout(Duration.ofSeconds(6)))
                .build();
    }

    // ========================================================
    // 2. 결제 Lambda와 주고받는 JSON 처리
    // ========================================================

    @Override
    public void handleRequest(InputStream input, OutputStream output, Context context) throws IOException {
        // 결제 Lambda가 인증 후 직접 전달한 JSON을 공통 snake_case 규칙으로 읽고 쓴다.
        var result = submit(new String(input.readAllBytes(), UTF_8));
        output.write(JsonUtils.toJson(result).getBytes(UTF_8));
    }

    // ========================================================
    // 3. 예약 요청 검증과 SQS FIFO 전송
    // ========================================================

    private Map<String, Object> submit(String json) {
        ReservationRequest request;
        try {
            request = JsonUtils.fromJson(json, ReservationRequest.class);
        } catch (RuntimeException invalidJson) {
            return invalidInput(null);
        }

        if (request == null || !validId(request.requestId(), 64)) {
            return invalidInput(null);
        }
        String requestId = request.requestId();
        if (request.schemaVersion() != 1 || !validId(request.cognitoSub(), 128) || request.requestHash() == null
                || !HASH_HEX.matcher(request.requestHash()).matches() || !validItinerary(request)) {
            return invalidInput(requestId);
        }

        // 최초 생성 시에만 null 해시가 허용된다. 수신한 해시는 교체하지 않고 검증한다.
        try {
            if (!RequestHashUtils.verifyHash(request, request.requestHash())) {
                return failure(requestId, "REQUEST_HASH_MISMATCH", "예약 요청 해시가 일치하지 않습니다.");
            }
        } catch (IllegalArgumentException invalidRequest) {
            return invalidInput(requestId);
        }

        if (queueUrl == null || queueUrl.isBlank()) {
            return queueFailure(requestId);
        }

        try {
            // MessageGroupId는 사용자별 처리 순서를 정하고, MessageDeduplicationId는 같은 사용자의 같은 요청을 구분한다.
            // 동일 사용자의 재시도에는 같은 FIFO 식별자를 사용한다. 최종 중복 검사는 Worker가 담당한다.
            String sub = request.cognitoSub();
            var message = SendMessageRequest.builder().queueUrl(queueUrl).messageGroupId(sha256Hex(sub))
                    .messageDeduplicationId(sha256Hex(sub + '\0' + requestId)).messageBody(JsonUtils.toJson(request))
                    .build();
            var response = sendMessage.apply(message);
            if (response == null || response.messageId() == null || response.messageId().isBlank()) {
                return queueFailure(requestId);
            }
            return Map.of("request_id", requestId, "status", "ACCEPTED", "message_id", response.messageId());
        } catch (RuntimeException sendFailure) {
            // 응답 유실 가능성이 있어 DB 상태를 변경하지 않는다. 개인정보와 SDK 예외 원문은 노출하지 않는다.
            return queueFailure(requestId);
        }
    }

    // ========================================================
    // 4. 승객 및 구간별 좌석 배정 검증
    // ========================================================

    private static boolean validItinerary(ReservationRequest request) {
        if (request.passengers() == null || request.passengers().isEmpty() || request.passengers().size() > 5
                || request.legs() == null || request.legs().isEmpty() || request.legs().size() > 2) {
            return false;
        }

        // DB passenger_ref는 SMALLINT UNSIGNED이며 한 요청 안에서 승객을 구분한다.
        var refs = new HashSet<Integer>();
        for (var passenger : request.passengers()) {
            if (passenger == null || passenger.passengerRef() < 1 || passenger.passengerRef() > 65535
                    || !refs.add(passenger.passengerRef()) || !fits(passenger.familyName(), 50)
                    || !fits(passenger.givenName(), 50)) {
                return false;
            }
        }

        // 각 구간에 모든 승객이 한 번씩만 등장해야 하며 같은 좌석을 중복 배정할 수 없다.
        var flights = new HashSet<Long>();
        for (var leg : request.legs()) {
            if (leg == null || leg.flightId() <= 0 || !flights.add(leg.flightId()) || leg.assignments() == null
                    || leg.assignments().size() != refs.size()) {
                return false;
            }
            var remaining = new HashSet<>(refs);
            var seats = new TreeSet<>(String.CASE_INSENSITIVE_ORDER);
            for (var assignment : leg.assignments()) {
                if (assignment == null || !remaining.remove(assignment.passengerRef()) || !fits(assignment.seatNo(), 4)
                        || !seats.add(assignment.seatNo().strip())) {
                    return false;
                }
            }
        }
        return true;
    }

    private static boolean fits(String value, int limit) {
        return value != null && !value.isBlank() && value.codePointCount(0, value.length()) <= limit;
    }

    // ========================================================
    // 5. FIFO 메시지 식별자 검증과 해시 생성
    // ========================================================

    private static boolean validId(String value, int limit) {
        // 두 식별자를 결합할 때 사용하는 구분 바이트는 입력에서 제외한다.
        return fits(value, limit) && value.indexOf('\0') < 0;
    }

    // FIFO 식별자 전용 해시. 예약 내용의 해시는 Common Layer가 검증한다.
    private static String sha256Hex(String value) {
        try {
            return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(value.getBytes(UTF_8)));
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    // ========================================================
    // 6. 입력 오류와 큐 전송 실패 응답 생성
    // ========================================================

    private static Map<String, Object> invalidInput(String requestId) {
        return failure(requestId, "INVALID_INPUT", "예약 요청 정보를 확인해 주세요.");
    }

    private static Map<String, Object> queueFailure(String requestId) {
        return failure(requestId, "QUEUE_SEND_FAILED", "예약 요청 전송 실패");
    }

    private static Map<String, Object> failure(String requestId, String code, String message) {
        // JSON 자체가 잘못된 경우에는 요청 ID를 알 수 없다.
        Map<String, Object> result = new LinkedHashMap<>();
        result.put("request_id", requestId);
        result.put("status", "FAILED");
        result.put("error", Map.of("code", code, "message", message));
        return result;
    }
}
