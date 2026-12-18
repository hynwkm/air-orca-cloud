/* 예약 처리 SQS Worker의 입력 검증, 처리 함수 호출 및 재시도 정책을 검증하는 단위 테스트 */
package com.airorca;

import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.Test;

import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;
import com.airorca.dto.ReservationResult;
import com.amazonaws.services.lambda.runtime.events.SQSEvent;

/**
 * ============================================================ Air Orca -
 * Process Reservation Handler Test
 * ============================================================
 *
 * 역할: - 실제 Common Layer를 이용한 JSON 변환 및 요청 해시 검증 - 유효한 SQS 요청만 예약 처리 함수에 전달되는지
 * 확인 - 시스템 오류 발생 시 Lambda 실행 실패로 전달되는지 확인 - 최종 결과 DTO 및 PNR 규격 확인
 *
 * 테스트 정책: - Handler의 테스트용 생성자에 처리 함수를 주입한다. - AWS, Secrets Manager, Aurora 및
 * 온프레미스 DB에는 접속하지 않는다. - DB 트랜잭션, 멱등성 및 행 잠금은 별도 MySQL 통합 테스트 대상이다.
 */
class ProcessReservationHandlerTest {

    private static final String SUB = "test-cognito-sub";

    // 처리 함수에 전달된 요청을 기록하여 호출 횟수와 내용을 검증한다.
    // JUnit은 기본적으로 테스트 메서드마다 새 인스턴스를 생성한다.
    private final List<ReservationEvent> received = new ArrayList<>();

    private final ProcessReservationHandler handler
            = new ProcessReservationHandler(received::add);

    private static ReservationEvent reservationEvent(
            ReservationRequest request) {
        return reservationEvent(
                request,
                ReservationEvent.EventType.RESERVATION_REQUESTED
        );
    }

    private static ReservationEvent reservationEvent(
            ReservationRequest request,
            ReservationEvent.EventType eventType) {
        return new ReservationEvent(
                eventType,
                request.requestId(),
                request.cognitoSub(),
                request.requestHash(),
                "a".repeat(64),
                request
        );
    }

    private static String eventBody(ReservationRequest request) {
        return JsonUtils.toJson(reservationEvent(request));
    }

    private static String rawEvent(String requestId, String reservationJson) {
        return """
            {
              "event_type": "RESERVATION_REQUESTED",
              "request_id": "%s",
              "cognito_sub": "%s",
              "request_hash": "%s",
              "confirmation_token_hash": "%s",
              "reservation": %s
            }
            """.formatted(
                requestId,
                SUB,
                "0".repeat(64),
                "a".repeat(64),
                reservationJson
        );
    }

    // ========================================================
    // 1. 정상 예약 메시지 처리
    // ========================================================
    @Test
    void acceptsValidOneWayRequest() {
        ReservationRequest request = signedRequest("request-001", false);
        ReservationEvent expected = reservationEvent(request);

        assertNull(handler.handleRequest(event(eventBody(request)), null));

        assertEquals(List.of(expected), received);
    }

    @Test
    void acceptsValidPaymentSucceededEvent() {
        ReservationRequest request = signedRequest("request-payment-001", false);

        ReservationEvent paymentEvent = reservationEvent(
                request,
                ReservationEvent.EventType.PAYMENT_SUCCEEDED
        );

        assertNull(handler.handleRequest(
                event(JsonUtils.toJson(paymentEvent)), null
        ));

        assertEquals(List.of(paymentEvent), received);
    }

    @Test
    void acceptsValidRoundTripRequest() {
        ReservationRequest request = signedRequest("request-002", true);
        ReservationEvent expected = reservationEvent(request);

        assertNull(handler.handleRequest(event(eventBody(request)), null));

        assertEquals(List.of(expected), received);
        assertEquals(2, received.get(0).reservation().legs().size());
        assertEquals(2, received.get(0).reservation().passengers().size());
    }

    // ========================================================
    // 2. SQS 이벤트 및 메시지 검증
    // ========================================================
    @Test
    void rejectsMissingOrEmptyEvent() {
        assertRejected(null, "INVALID_SQS_EVENT");

        SQSEvent noRecords = new SQSEvent();
        noRecords.setRecords(null);
        assertRejected(noRecords, "INVALID_SQS_EVENT");

        assertRejected(event(), "INVALID_SQS_EVENT");
    }

    @Test
    void rejectsMissingOrBlankBody() {
        assertRejected(event((String) null), "INVALID_MESSAGE_BODY");
        assertRejected(event("   "), "INVALID_MESSAGE_BODY");
    }

    @Test
    void rejectsMalformedJson() {
        assertRejected(event("{invalid-json"), "INVALID_RESERVATION_EVENT");
        assertRejected(event("null"), "INVALID_RESERVATION_EVENT");
    }

    @Test
    void rejectsMissingRequestHash() {
        ReservationRequest request = unsignedRequest("request-003", false);

        assertRejected(
                event(JsonUtils.toJson(reservationEvent(request))),
                "INVALID_RESERVATION_EVENT"
        );
    }

    @Test
    void rejectsTamperedRequest() {
        ReservationRequest original = signedRequest("request-004", false);

        ReservationRequest tampered = new ReservationRequest(
                original.schemaVersion(),
                original.requestId(),
                original.cognitoSub(),
                original.requestHash(),
                original.passengers(),
                List.of(new Leg(1001L, List.of(new Assignment(1, "12B"))))
        );

        assertRejected(
                event(eventBody(tampered)),
                "REQUEST_HASH_MISMATCH"
        );
    }

    // ========================================================
    // 3. DB 입력 범위 및 업무 조건 검증
    // ========================================================
    @Test
    void rejectsPassengerRefOutsideDatabaseRange() {
        String requestId = "request-005";

        assertRejected(
                event(rawEvent(requestId, rawRequest(65536, requestId))),
                "INVALID_RESERVATION_EVENT"
        );
    }

    @Test
    void rejectsNulInRequestId() {
        String body = """
            {
              "event_type": "RESERVATION_REQUESTED",
              "request_id": "request-\\u0000006",
              "cognito_sub": "test-cognito-sub",
              "request_hash": "%s",
              "confirmation_token_hash": "%s",
              "reservation": {
                "schema_version": 1,
                "request_id": "request-\\u0000006",
                "cognito_sub": "test-cognito-sub",
                "request_hash": "%s",
                "passengers": [
                  {"passenger_ref": 1, "family_name": "김", "given_name": "하늘"}
                ],
                "legs": [
                  {"flight_id": 1001, "assignments": [
                    {"passenger_ref": 1, "seat_no": "12A"}
                  ]}
                ]
              }
            }
            """.formatted(
                "0".repeat(64),
                "a".repeat(64),
                "0".repeat(64)
        );

        assertRejected(event(body), "INVALID_RESERVATION_EVENT");
    }

    @Test
    void rejectsDuplicateSeatAssignment() {

        // 서로 다른 승객에게 동일한 좌석을 배정한 잘못된 메시지이다.
        String body = """
            {
              "schema_version": 1,
              "request_id": "request-007",
              "cognito_sub": "test-cognito-sub",
              "request_hash": "%s",
              "passengers": [
                {"passenger_ref": 1, "family_name": "김", "given_name": "하늘"},
                {"passenger_ref": 2, "family_name": "이", "given_name": "바다"}
              ],
              "legs": [{"flight_id": 1001, "assignments": [
                {"passenger_ref": 1, "seat_no": "12A"},
                {"passenger_ref": 2, "seat_no": "12a"}
              ]}]
            }
            """.formatted("0".repeat(64));

        assertRejected(
                event(rawEvent("request-007", body)),
                "INVALID_RESERVATION_EVENT"
        );
    }

    // ========================================================
    // 4. 시스템 오류 및 SQS 재시도 제어
    // ========================================================
    @Test
    void propagatesSqlFailureWithoutSensitiveDetails() {
        ProcessReservationHandler failing = new ProcessReservationHandler(reservationEvent -> {
            received.add(reservationEvent);
            throw new SQLException("internal database details", "40001", 1213);
        });

        assertProcessingFailure(
                failing,
                event(eventBody(signedRequest("request-008", false)))
        );

        assertEquals(1, received.size());
    }

    @Test
    void propagatesUnexpectedRuntimeFailure() {
        ProcessReservationHandler failing = new ProcessReservationHandler(reservationEvent -> {
            received.add(reservationEvent);
            throw new IllegalArgumentException("internal processing details");
        });

        assertProcessingFailure(
                failing,
                event(eventBody(signedRequest("request-009", false)))
        );

        assertEquals(1, received.size());
    }

    @Test
    void stopsBatchAtFirstFailure() {
        ReservationRequest first = signedRequest("batch-001", false);
        ReservationRequest second = signedRequest("batch-002", false);
        ReservationRequest third = signedRequest("batch-003", false);

        ProcessReservationHandler failing = new ProcessReservationHandler(reservationEvent -> {
            received.add(reservationEvent);

            if (reservationEvent.requestId().equals(second.requestId())) {
                throw new SQLException("simulated DB failure");
            }
        });

        // 첫 번째 실패가 발생하면 이후 메시지는 처리하지 않는다.
        assertProcessingFailure(
                failing,
                event(
                        eventBody(first),
                        eventBody(second),
                        eventBody(third)
                )
        );

        assertEquals(
                List.of(reservationEvent(first), reservationEvent(second)),
                received
        );
    }

    @Test
    void passesRedeliveredMessageToServiceAgain() {
        ReservationRequest request = signedRequest("request-010", false);
        ReservationEvent expected = reservationEvent(request);
        String body = eventBody(request);

        // Handler는 중복 메시지도 처리 함수에 전달한다.
        // 실제 중복 예약 방지는 Service와 DB의 책임이다.
        assertNull(handler.handleRequest(event(body), null));
        assertNull(handler.handleRequest(event(body), null));

        assertEquals(List.of(expected, expected), received);
    }

    // ========================================================
    // 5. 예약 결과 DTO 및 PNR 규격 검증
    // ========================================================
    @Test
    void createsExpectedResultData() {

        assertEquals(Map.of("request_id", "request-011", "status", "CONFIRMED",
                "reservation_id", 7001L, "pnr", "H7K2Q9"),
                ReservationResult.confirmed("request-011", 7001L, "H7K2Q9").toResultData());

        assertEquals(Map.of("request_id", "request-011", "status", "SEAT_CONFLICT",
                "error", Map.of("code", "SEAT_CONFLICT", "message",
                        "이미 예약되었거나 선택할 수 없는 좌석입니다.")),
                ReservationResult.seatConflict("request-011").toResultData());

        assertEquals(Map.of("request_id", "request-011", "status", "FAILED",
                "error", Map.of("code", "RESERVATION_FAILED", "message",
                        "예약 처리에 실패했습니다.")),
                ReservationResult.failed("request-011").toResultData());
    }

    @Test
    void generatesPnrWithExpectedFormat() {

        // 무작위 값의 중복 여부가 아닌 계약상 길이와 문자 집합을 검증한다.
        // PNR의 유일성은 MySQL UNIQUE 제약조건으로 검증해야 한다.
        for (int i = 0; i < 1000; i++) {
            assertTrue(PnrGenerator.generate().matches("[A-Z0-9]{6}"));
        }
    }

    // ========================================================
    // 6. 공통 테스트 데이터 및 검증 메서드
    // ========================================================
    private static ReservationRequest unsignedRequest(String id, boolean roundTrip) {

        List<Passenger> passengers = roundTrip
                ? List.of(new Passenger(1, "김", "하늘"), new Passenger(2, "이", "바다"))
                : List.of(new Passenger(1, "김", "하늘"));

        List<Leg> legs = roundTrip
                ? List.of(new Leg(1001L, List.of(new Assignment(1, "12A"),
                        new Assignment(2, "12B"))),
                        new Leg(1002L, List.of(new Assignment(1, "14A"),
                                new Assignment(2, "14B"))))
                : List.of(new Leg(1001L, List.of(new Assignment(1, "12A"))));

        return new ReservationRequest(1, id, SUB, null, passengers, legs);
    }

    private static ReservationRequest signedRequest(String id, boolean roundTrip) {

        // HandlePayment와 같은 방식으로 실제 SHA-256 해시를 생성한다.
        ReservationRequest unsigned = unsignedRequest(id, roundTrip);

        return new ReservationRequest(unsigned.schemaVersion(), unsigned.requestId(),
                unsigned.cognitoSub(), RequestHashUtils.generateHashHex(unsigned),
                unsigned.passengers(), unsigned.legs());
    }

    private static String rawRequest(int passengerRef, String requestId) {

        // 형식은 올바르지만 업무 검증에서 거부되어야 하는 메시지에 사용한다.
        // 해시는 설명용 64자리 값이며 정상 요청 테스트에서는 사용하지 않는다.
        return """
            {
              "schema_version": 1,
              "request_id": "%s",
              "cognito_sub": "test-cognito-sub",
              "request_hash": "%s",
              "passengers": [{"passenger_ref": %d, "family_name": "김", "given_name": "하늘"}],
              "legs": [{"flight_id": 1001, "assignments": [
                {"passenger_ref": %d, "seat_no": "12A"}
              ]}]
            }
            """.formatted(requestId, "0".repeat(64), passengerRef, passengerRef);
    }

    private static SQSEvent event(String... bodies) {

        // AWS 호출 없이 실제 Lambda Events 라이브러리의 이벤트 객체를 구성한다.
        List<SQSEvent.SQSMessage> records = new ArrayList<>();

        for (String body : bodies) {
            SQSEvent.SQSMessage message = new SQSEvent.SQSMessage();

            message.setMessageId("test-message-" + records.size());
            message.setBody(body);
            records.add(message);
        }

        SQSEvent event = new SQSEvent();
        event.setRecords(records);

        return event;
    }

    private void assertRejected(SQSEvent event, String code) {

        IllegalStateException failure = assertThrows(IllegalStateException.class,
                () -> handler.handleRequest(event, null));

        assertEquals(code, failure.getMessage());
        assertNull(failure.getCause());

        assertTrue(received.isEmpty(), "잘못된 요청은 처리 함수에 전달되면 안 된다.");
    }

    private static void assertProcessingFailure(ProcessReservationHandler failing,
            SQSEvent event) {

        IllegalStateException failure = assertThrows(IllegalStateException.class,
                () -> failing.handleRequest(event, null));

        assertEquals("RESERVATION_PROCESSING_ERROR", failure.getMessage());

        // 원본 SQL 오류 또는 내부 데이터가 예외 원인으로 노출되지 않아야 한다.
        assertNull(failure.getCause());
    }
}
