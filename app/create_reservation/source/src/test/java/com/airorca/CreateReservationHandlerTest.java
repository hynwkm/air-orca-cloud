package com.airorca;

import static java.nio.charset.StandardCharsets.UTF_8;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.fail;
import org.junit.jupiter.api.Test;

import com.airorca.common.JsonUtils;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationEvent.EventType;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

import software.amazon.awssdk.services.sqs.model.SendMessageRequest;
import software.amazon.awssdk.services.sqs.model.SendMessageResponse;

class CreateReservationHandlerTest {

    private static final byte[] TEST_KEY = new byte[48];

    private static final String QUEUE
            = "https://example.com/reservations.fifo";

    private static final String REQUEST_JSON = """
            {
              "request_id": "req-1",
              "passengers": [
                {
                  "passenger_ref": 1,
                  "family_name": "김",
                  "given_name": "하늘"
                },
                {
                  "passenger_ref": 2,
                  "family_name": "이",
                  "given_name": "바다"
                }
              ],
              "legs": [
                {
                  "flight_id": 1001,
                  "assignments": [
                    {"passenger_ref": 1, "seat_no": "12A"},
                    {"passenger_ref": 2, "seat_no": "12B"}
                  ]
                }
              ]
            }
            """;

    private final List<SendMessageRequest> sent = new ArrayList<>();

    private final CreateReservationHandler handler
            = new CreateReservationHandler(QUEUE, TEST_KEY, message -> {
                sent.add(message);
                return SendMessageResponse.builder()
                        .messageId("sqs-123")
                        .build();
            });

    private static APIGatewayProxyRequestEvent request(
            String body,
            String cognitoSub) {

        var requestContext
                = new APIGatewayProxyRequestEvent.ProxyRequestContext();

        requestContext.setAuthorizer(Map.of(
                "claims",
                Map.of("sub", cognitoSub)
        ));

        return new APIGatewayProxyRequestEvent()
                .withBody(body)
                .withRequestContext(requestContext);
    }

    private static APIGatewayProxyResponseEvent invoke(
            CreateReservationHandler target,
            String body) {

        return target.handleRequest(
                request(body, "user-a"),
                null
        );
    }

    private static void assertError(
            APIGatewayProxyResponseEvent response,
            int statusCode,
            String errorCode) {

        assertEquals(statusCode, response.getStatusCode());

        Map<?, ?> body = JsonUtils.fromJson(
                response.getBody(),
                Map.class
        );

        Map<?, ?> error
                = assertInstanceOf(Map.class, body.get("error"));

        assertEquals(errorCode, error.get("code"));
        assertFalse(
                assertInstanceOf(String.class, error.get("message"))
                        .isBlank()
        );
    }

    @Test
    void acceptsReservationAndSendsEvent() {

        var response = invoke(handler, REQUEST_JSON);

        assertEquals(202, response.getStatusCode());

        Map<?, ?> body = JsonUtils.fromJson(
                response.getBody(),
                Map.class
        );

        assertEquals("req-1", body.get("request_id"));
        assertEquals("ACCEPTED", body.get("status"));

        String confirmationToken = assertInstanceOf(
                String.class,
                body.get("confirmation_token")
        );

        assertTrue(confirmationToken.matches("[A-Za-z0-9_-]{43}"));

        assertEquals(1, sent.size());

        var message = sent.getFirst();

        assertEquals(QUEUE, message.queueUrl());

        ReservationEvent event = JsonUtils.fromJson(
                message.messageBody(),
                ReservationEvent.class
        );

        String expectedTokenHash;

        try {
            expectedTokenHash = HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256")
                            .digest(confirmationToken.getBytes(UTF_8))
            );
        } catch (NoSuchAlgorithmException e) {
            throw new AssertionError(e);
        }

        assertEquals(expectedTokenHash, event.confirmationTokenHash());
        assertFalse(message.messageBody().contains(confirmationToken));

        assertEquals(EventType.RESERVATION_REQUESTED, event.eventType());
        assertEquals("req-1", event.requestId());
        assertEquals("user-a", event.cognitoSub());

        assertNotNull(event.requestHash());
        assertEquals(64, event.requestHash().length());

        assertEquals(event.requestHash(), event.reservation().requestHash());
        assertEquals("user-a", event.reservation().cognitoSub());

        assertEquals(2, event.reservation().passengers().size());
        assertEquals(1, event.reservation().legs().size());

        assertEquals(1, event.reservation().passengers().getFirst().passengerRef());
    }

    private static String token(APIGatewayProxyResponseEvent response) {
        assertEquals(202, response.getStatusCode());
        return (String) JsonUtils.fromJson(response.getBody(), Map.class).get("confirmation_token");
    }

    @Test
    void retryAfterLostResponseUsesSameTokenEvenOnAnotherInstance() {
        var retry = new CreateReservationHandler(QUEUE, TEST_KEY, message -> {
            sent.add(message);
            return SendMessageResponse.builder().messageId("retry").build();
        });
        String original = token(invoke(handler, REQUEST_JSON));
        assertEquals(original, token(invoke(retry, REQUEST_JSON)));
        assertEquals(sent.getFirst().messageBody(), sent.getLast().messageBody());
        assertNotEquals(original, token(invoke(retry, REQUEST_JSON.replace("12A", "13A"))));
        assertNotEquals(original, token(invoke(retry, REQUEST_JSON.replace("req-1", "req-2"))));
        assertNotEquals(original, token(retry.handleRequest(request(REQUEST_JSON, "user-b"), null)));
    }

    @Test
    void keepsFifoIdsOnRetryAndSeparatesRequestsAndOwners() {

        invoke(handler, REQUEST_JSON);
        invoke(handler, REQUEST_JSON);

        String secondRequest = REQUEST_JSON.replace("req-1", "req-2");
        invoke(handler, secondRequest);

        var differentOwner = handler.handleRequest(
                request(REQUEST_JSON, "user-b"),
                null
        );

        assertEquals(202, differentOwner.getStatusCode());
        assertEquals(4, sent.size());

        var first = sent.getFirst();

        // Same request and owner: IDs remain identical on retry.
        assertEquals(
                first.messageGroupId(),
                sent.get(1).messageGroupId()
        );

        assertEquals(
                first.messageDeduplicationId(),
                sent.get(1).messageDeduplicationId()
        );

        // Different request: both IDs change.
        assertNotEquals(
                first.messageGroupId(),
                sent.get(2).messageGroupId()
        );

        assertNotEquals(
                first.messageDeduplicationId(),
                sent.get(2).messageDeduplicationId()
        );

        // Different owner: both IDs change.
        assertNotEquals(
                first.messageGroupId(),
                sent.get(3).messageGroupId()
        );

        assertNotEquals(
                first.messageDeduplicationId(),
                sent.get(3).messageDeduplicationId()
        );
    }

    @Test
    void rejectsMalformedAndEmptyRequests() {

        for (String json : List.of(
                "",
                "{",
                "null",
                "{}",
                """
                {"request_id":"req-1"}
                """
        )) {
            var response = invoke(handler, json);
            assertEquals(400, response.getStatusCode());
        }

        assertTrue(sent.isEmpty());
    }

    @Test
    void rejectsInvalidPassengerAssignments() {

        String invalid = REQUEST_JSON.replace(
                "\"passenger_ref\": 2, \"seat_no\": \"12B\"",
                "\"passenger_ref\": 3, \"seat_no\": \"12B\""
        );

        var response = invoke(handler, invalid);

        assertEquals(400, response.getStatusCode());
        assertTrue(sent.isEmpty());
    }

    @Test
    void rejectsPassengerReferenceOutsideDatabaseRange() {

        for (int invalidRef : List.of(0, 65536)) {

            String invalid = REQUEST_JSON.replace(
                    "\"passenger_ref\": 1",
                    "\"passenger_ref\": " + invalidRef
            );

            assertEquals(
                    400,
                    invoke(handler, invalid).getStatusCode()
            );
        }

        assertTrue(sent.isEmpty());
    }

    @Test
    void rejectsMissingAuthentication() {

        var event = new APIGatewayProxyRequestEvent()
                .withBody(REQUEST_JSON);

        var response = handler.handleRequest(event, null);

        assertEquals(401, response.getStatusCode());
        assertTrue(sent.isEmpty());
    }

    @Test
    void acceptsBase64EncodedRequest() {

        String encoded = Base64.getEncoder()
                .encodeToString(REQUEST_JSON.getBytes(UTF_8));

        var event = request(encoded, "user-a")
                .withIsBase64Encoded(true);

        var response = handler.handleRequest(event, null);

        assertEquals(202, response.getStatusCode());
        assertEquals(1, sent.size());
    }

    @Test
    void failsWithoutQueueUrl() {

        var missingQueue = new CreateReservationHandler(
                null,
                TEST_KEY,
                message -> fail("Should not send without a queue URL")
        );

        var response = invoke(missingQueue, REQUEST_JSON);

        assertError(response, 503, "QUEUE_SEND_FAILED");
    }

    @Test
    void hidesQueueExceptionDetails() {

        var unavailable = new CreateReservationHandler(
                QUEUE,
                TEST_KEY,
                message -> {
                    throw new IllegalStateException(
                            "private-queue-details"
                    );
                }
        );

        var response = invoke(unavailable, REQUEST_JSON);

        assertError(response, 503, "QUEUE_SEND_FAILED");

        assertFalse(
                response.getBody().contains("private-queue-details")
        );
    }

    @Test
    void rejectsEmptySqsMessageId() {

        var noReceipt = new CreateReservationHandler(
                QUEUE,
                TEST_KEY,
                message -> SendMessageResponse.builder()
                        .messageId(" ")
                        .build()
        );

        var response = invoke(noReceipt, REQUEST_JSON);

        assertError(response, 503, "QUEUE_SEND_FAILED");
    }
}
