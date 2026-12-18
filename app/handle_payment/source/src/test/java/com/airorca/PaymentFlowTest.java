package com.airorca;

import java.lang.reflect.Proxy;
import static java.nio.charset.StandardCharsets.UTF_8;
import java.security.MessageDigest;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.Test;

import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent.ProxyRequestContext;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;

class PaymentFlowTest extends BookingDatabaseFixture {

    private static final String TOKEN = "A".repeat(43);
    private static final String QUEUE_URL = "https://sqs.ap-northeast-2.amazonaws.com/123456789012/test.fifo";

    private final AtomicReference<SendMessageRequest> sent
            = new AtomicReference<>();

    private final SqsClient sqs = (SqsClient) Proxy.newProxyInstance(
            getClass().getClassLoader(),
            new Class<?>[]{SqsClient.class},
            (proxy, method, args) -> {
                if (method.getName().equals("sendMessage")) {
                    sent.set((SendMessageRequest) args[0]);
                    return null;
                }
                if (method.getName().equals("close")) {
                    return null;
                }
                if (method.getName().equals("toString")) {
                    return "TestSqsClient";
                }
                if (method.getName().equals("hashCode")) {
                    return System.identityHashCode(proxy);
                }
                if (method.getName().equals("equals")) {
                    return proxy == args[0];
                }
                return null;
            });

    private final HandlePaymentHandler handler
            = new HandlePaymentHandler(
                    repository,
                    new ReservationInvoker(sqs, QUEUE_URL));

    private final ReservationRequest request = createRequest();

    private static ReservationRequest createRequest() {
        ReservationRequest initial = new ReservationRequest(
                1,
                "req-1",
                "owner",
                null,
                List.of(new Passenger(1, "김", "하늘")),
                List.of(new Leg(
                        1001,
                        List.of(new Assignment(1, "12A")))));

        String hash = RequestHashUtils.generateHashHex(initial);

        return new ReservationRequest(
                1,
                "req-1",
                "owner",
                hash,
                initial.passengers(),
                initial.legs());
    }

    private void insertBooking(String status) throws Exception {
        byte[] requestHash
                = RequestHashUtils.hexToBytes(request.requestHash());

        byte[] tokenHash = MessageDigest.getInstance("SHA-256")
                .digest(TOKEN.getBytes(UTF_8));

        try (var insert = fixture.prepareStatement("""
                INSERT INTO booking_request (
                    cognito_sub,
                    request_id,
                    request_hash,
                    request_data,
                    confirmation_token_hash,
                    status
                ) VALUES (?, ?, ?, ?, ?, ?)
                """)) {
            insert.setString(1, "owner");
            insert.setString(2, "req-1");
            insert.setBytes(3, requestHash);
            insert.setString(4, JsonUtils.toJson(request));
            insert.setBytes(5, tokenHash);
            insert.setString(6, status);
            insert.executeUpdate();
        }

        if ("CONFIRMED".equals(status)) {
            try (var reservation = fixture.prepareStatement("""
            INSERT INTO reservation (
                reservation_id, cognito_sub, pnr, status, created_at
            ) VALUES (?, ?, ?, ?, ?)
            """)) {
                reservation.setLong(1, 7001);
                reservation.setString(2, "owner");
                reservation.setString(3, "ABC123");
                reservation.setString(4, "CONFIRMED");
                reservation.setString(5, "2026-12-18");

                reservation.executeUpdate();
            }

            try (var update = fixture.prepareStatement("""
            UPDATE booking_request
            SET reservation_id = 7001
            WHERE cognito_sub = 'owner' AND request_id = 'req-1'
            """)) {
                update.executeUpdate();
            }
        }
    }

    private static APIGatewayProxyRequestEvent event(
            String owner, String route, String body) {

        var context = new ProxyRequestContext();
        context.setAuthorizer(Map.of("claims", Map.of("sub", owner)));

        String[] parts = route.split(" ", 2);

        return new APIGatewayProxyRequestEvent()
                .withRequestContext(context)
                .withHttpMethod(parts[0])
                .withResource(parts[1])
                .withBody(body);
    }

    private APIGatewayProxyResponseEvent pay(
            String owner, String outcome) {

        String body = JsonUtils.toJson(Map.of(
                "request_id", "req-1",
                "confirmation_token", TOKEN,
                "outcome", outcome));

        return handler.handleRequest(
                event(owner, "POST /payments", body), null);
    }

    private static Map<?, ?> responseBody(
            APIGatewayProxyResponseEvent response) {

        return JsonUtils.fromJson(response.getBody(), Map.class);
    }

    @Test
    void expiredHoldIsVisibleBeforeCleanupAndCannotPublishPayment() throws Exception {
        insertBooking("PAYMENT_PENDING");
        try (var sql = fixture.createStatement()) {
            sql.execute("UPDATE seat_hold SET expires_at = CURRENT_TIMESTAMP");
        }
        var lookup = handler.handleRequest(event("owner", "POST /api/payments/result",
                JsonUtils.toJson(Map.of("confirmation_token", TOKEN))), null);
        assertEquals("EXPIRED", responseBody(lookup).get("status"));
        assertEquals("EXPIRED", responseBody(pay("owner", "APPROVE")).get("status"));
        org.junit.jupiter.api.Assertions.assertNull(sent.get());
    }

    @Test
    void approvalPublishesPaymentSucceededEvent() throws Exception {
        insertBooking("PAYMENT_PENDING");

        var response = pay("owner", "APPROVE");

        assertEquals(202, response.getStatusCode());
        assertEquals("PAYMENT_PENDING",
                responseBody(response).get("status"));

        SendMessageRequest message = sent.get();
        assertNotNull(message);

        assertEquals(QUEUE_URL, message.queueUrl());
        assertEquals(64, message.messageGroupId().length());
        assertEquals(64, message.messageDeduplicationId().length());

        ReservationEvent published
                = JsonUtils.fromJson(
                        message.messageBody(),
                        ReservationEvent.class);

        assertEquals(
                ReservationEvent.EventType.PAYMENT_SUCCEEDED,
                published.eventType());

        assertEquals("req-1", published.requestId());
        assertEquals("owner", published.cognitoSub());
        assertEquals(request.requestHash(), published.requestHash());
        assertEquals(request, published.reservation());
        assertTrue(MessageDigest.isEqual(
                MessageDigest.getInstance("SHA-256").digest(TOKEN.getBytes(UTF_8)),
                java.util.HexFormat.of().parseHex(published.confirmationTokenHash())
        ));
    }

    @Test
    void declineAndCancelDoNotPublishEvents() throws Exception {
        insertBooking("PAYMENT_PENDING");

        var declined = pay("owner", "DECLINE");
        assertEquals(200, declined.getStatusCode());
        assertEquals("DECLINED",
                responseBody(declined).get("status"));
        assertFalse(sent.get() != null);

        var cancelled = pay("owner", "CANCEL");
        assertEquals(200, cancelled.getStatusCode());
        assertEquals("CANCELLED",
                responseBody(cancelled).get("status"));

        assertEquals(null, sent.get());
    }

    @Test
    void wrongOwnerCannotSubmitPayment() throws Exception {
        insertBooking("PAYMENT_PENDING");

        var response = pay("other", "APPROVE");

        assertEquals(404, response.getStatusCode());
        assertEquals(null, sent.get());
    }

    @Test
    void bookingNotReadyCannotSubmitPayment() throws Exception {
        insertBooking("PENDING");

        var response = pay("owner", "APPROVE");

        assertEquals(200, response.getStatusCode());
        assertEquals("PENDING",
                responseBody(response).get("status"));
        assertEquals(null, sent.get());
    }

    @Test
    void confirmedBookingIsNotSubmittedAgain() throws Exception {
        insertBooking("CONFIRMED");

        var response = pay("owner", "APPROVE");

        assertEquals(200, response.getStatusCode());
        assertEquals("CONFIRMED",
                responseBody(response).get("status"));
        assertEquals(null, sent.get());
    }
}
