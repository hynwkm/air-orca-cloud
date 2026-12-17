package com.airorca;

import static java.nio.charset.StandardCharsets.UTF_8;
import java.security.MessageDigest;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.fail;
import org.junit.jupiter.api.Test;

import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationRequest;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent.ProxyRequestContext;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

import software.amazon.awssdk.core.SdkBytes;
import software.amazon.awssdk.services.lambda.model.InvokeResponse;

class PaymentFlowTest extends BookingDatabaseFixture {

    private static final String BODY = """
            {"request_id":"req-1","outcome":"APPROVE",
             "passengers":[{"passenger_ref":1,"family_name":"김","given_name":"하늘"}],
             "legs":[{"flight_id":1001,"assignments":[{"passenger_ref":1,"seat_no":"12A"}]}]}
            """;
    private final List<ReservationRequest> sent = new ArrayList<>();
    private boolean accepted = true;

    // DB는 실제 저장소를 사용하고 AWS Invoke 경계에서만 접수 응답을 대신한다.
    private final HandlePaymentHandler handler = new HandlePaymentHandler(repository,
            new ReservationInvoker("test-function", input -> {
                var request = JsonUtils.fromJson(input.payload().asUtf8String(), ReservationRequest.class);
                sent.add(request);
                try (var sql = fixture.createStatement(); var rows = sql.executeQuery("SELECT status FROM booking_request")) {
                    assertTrue(rows.next(), "커밋된 요청이 있어야 전송할 수 있습니다.");
                    assertEquals("PENDING", rows.getString(1));
                } catch (SQLException failure) {
                    throw new AssertionError(failure);
                }
                String receipt = accepted
                        ? "{\"request_id\":\"req-1\",\"status\":\"ACCEPTED\",\"message_id\":\"sqs-1\"}"
                        : "{\"request_id\":\"req-1\",\"status\":\"FAILED\"}";
                return InvokeResponse.builder().statusCode(200).payload(SdkBytes.fromUtf8String(receipt)).build();
            }));

    private static APIGatewayProxyRequestEvent event(String owner, String route, String body) {
        var context = new ProxyRequestContext();
        context.setAuthorizer(Map.of("claims", Map.of("sub", owner)));
        String[] parts = route.split(" ", 2);
        return new APIGatewayProxyRequestEvent().withRequestContext(context).withHttpMethod(parts[0])
                .withResource(parts[1]).withBody(body);
    }

    private static Map<?, ?> body(APIGatewayProxyResponseEvent response, int expectedStatus) {
        assertEquals(expectedStatus, response.getStatusCode(), response.getBody());
        return JsonUtils.fromJson(response.getBody(), Map.class);
    }

    private static String errorCode(Map<?, ?> body) {
        return (String) assertInstanceOf(Map.class, body.get("error")).get("code");
    }

    private Map<?, ?> pay(String json, int status) {
        return body(handler.handleRequest(event("owner", "POST /payments", json), null), status);
    }

    private Map<?, ?> lookup(String owner, String token, int status) {
        String json = JsonUtils.toJson(Map.of("confirmation_token", token));
        return body(handler.handleRequest(event(owner, "POST /payments/result", json), null), status);
    }

    @Test
    void requiresAuthenticationAndValidRequest() {
        assertEquals("UNAUTHORIZED",
                errorCode(body(handler.handleRequest(new APIGatewayProxyRequestEvent(), null), 401)));
        for (String json : List.of("", "{", "null", "{}", BODY.replace("APPROVE", "CARD"), BODY.replace("1001", "0"),
                BODY.replace("ref\":1", "ref\":65536"))) {
            assertEquals("INVALID_INPUT", errorCode(pay(json, 400)));
        }
        assertEquals("NOT_FOUND",
                errorCode(body(handler.handleRequest(event("owner", "GET /payments", null), null), 404)));
        assertTrue(sent.isEmpty());
    }

    @Test
    void declineAndCancelNeverCreateOrSubmitBookings() throws SQLException {
        assertEquals("DECLINED", pay(BODY.replace("APPROVE", "DECLINE"), 200).get("status"));
        assertEquals("CANCELLED", pay(BODY.replace("APPROVE", "CANCEL"), 200).get("status"));
        assertTrue(sent.isEmpty());
        try (var sql = fixture.createStatement(); var rows = sql.executeQuery("SELECT * FROM booking_request")) {
            assertFalse(rows.next());
        }
    }

    @Test
    void storesOnlyTokenHashAndRestrictsLookupToOwner() throws Exception {
        var result = pay(BODY, 202);
        assertEquals("PENDING", result.get("status"));
        String token = (String) result.get("confirmation_token");
        assertTrue(token.matches("[A-Za-z0-9_-]{43}"));
        assertEquals(32, Base64.getUrlDecoder().decode(token).length);
        var request = sent.getFirst();
        assertEquals("owner", request.cognitoSub());
        assertTrue(RequestHashUtils.verifyHash(request, request.requestHash()));
        try (var sql = fixture.createStatement(); var rows = sql.executeQuery("SELECT confirmation_token_hash FROM booking_request")) {
            assertTrue(rows.next());
            assertArrayEquals(MessageDigest.getInstance("SHA-256").digest(token.getBytes(UTF_8)), rows.getBytes(1));
        }
        assertEquals(Map.of("request_id", "req-1", "status", "PENDING"), lookup("owner", token, 200));
        assertEquals("NOT_FOUND", errorCode(lookup("other", token, 404)));
        assertEquals("NOT_FOUND", errorCode(lookup("owner", "unknown", 404)));
    }

    @Test
    void retriesFailedSubmissionWithSameIdAndRotatesToken() {
        accepted = false;
        var unavailable = pay(BODY, 503);
        assertEquals("SERVICE_UNAVAILABLE", errorCode(unavailable));
        assertFalse(unavailable.containsKey("confirmation_token"));
        accepted = true;
        String first = (String) pay(BODY, 202).get("confirmation_token");
        String second = (String) pay(BODY, 202).get("confirmation_token");
        assertNotEquals(first, second);
        assertEquals(3, sent.size());
        assertEquals(sent.getFirst(), sent.getLast());
        lookup("owner", first, 404);
        assertEquals("REQUEST_HASH_MISMATCH", errorCode(pay(BODY.replace("12A", "12B"), 409)));
        assertEquals("PENDING", pay(BODY.replace("APPROVE", "CANCEL"), 200).get("status"));
        lookup("owner", second, 200);
        assertEquals(3, sent.size());
    }

    @Test
    void returnsWorkerConfirmationOnLookupAndRetryWithoutResending() throws SQLException {
        String token = (String) pay(BODY, 202).get("confirmation_token");
        try (var sql = fixture.createStatement()) {
            sql.execute("INSERT INTO reservation VALUES (7001,'owner','A1B2C3','CONFIRMED','2026-01-01')");
            sql.execute("UPDATE booking_request SET status='CONFIRMED', reservation_id=7001");
        }
        var result = lookup("owner", token, 200);
        assertEquals("A1B2C3", result.get("pnr"));
        assertEquals(7001, ((Number) result.get("reservation_id")).longValue());
        assertEquals(result, pay(BODY, 200));
        assertEquals(1, sent.size());
        var list = body(handler.handleRequest(event("owner", "GET /reservations", null), null), 200);
        assertEquals(1, assertInstanceOf(List.class, list.get("reservations")).size());
        assertEquals(Map.of("reservations", List.of()),
                body(handler.handleRequest(event("other", "GET /reservations", null), null), 200));
    }

    @Test
    void returnsTerminalFailuresAsBusinessResults() throws SQLException {
        String token = (String) pay(BODY, 202).get("confirmation_token");
        try (var update = fixture.prepareStatement("UPDATE booking_request SET status=?")) {
            for (String status : List.of("SEAT_CONFLICT", "FAILED")) {
                update.setString(1, status);
                update.executeUpdate();
                var result = lookup("owner", token, 200);
                assertEquals(status, result.get("status"));
                assertEquals(status.equals("FAILED") ? "RESERVATION_FAILED" : status, errorCode(result));
                assertEquals(result, pay(BODY, 200));
            }
        }
        assertEquals(1, sent.size());
    }

    @Test
    void hidesDatabaseDetailsAndSkipsInvokeOnFailure() {
        var broken = new HandlePaymentHandler(new BookingRepository(() -> {
            throw new SQLException("private-db-detail");
        }), new ReservationInvoker("test", request -> fail("DB 오류 후 전송 시도")));
        var response = broken.handleRequest(event("owner", "POST /payments", BODY), null);
        assertEquals("INTERNAL_SERVER_ERROR", errorCode(body(response, 500)));
        assertFalse(response.getBody().contains("private-db-detail"));
    }
}
