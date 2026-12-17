package com.airorca;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import static java.nio.charset.StandardCharsets.UTF_8;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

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
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;

import software.amazon.awssdk.services.sqs.model.SendMessageRequest;
import software.amazon.awssdk.services.sqs.model.SendMessageResponse;

class CreateReservationHandlerTest {

    private static final String QUEUE = "https://example.com/reservations.fifo";
    private static final List<Passenger> PASSENGERS = List.of(new Passenger(1, "김", "하늘"), new Passenger(2, "이", "바다"));
    private static final Leg OUTBOUND = new Leg(1001, List.of(new Assignment(1, "12A"), new Assignment(2, "12B")));
    private static final Leg INBOUND = new Leg(1002, List.of(new Assignment(1, "1A"), new Assignment(2, "1B")));

    // AWS 호출을 대신해 SDK에 전달되는 실제 메시지를 수집한다.
    private final List<SendMessageRequest> sent = new ArrayList<>();
    private final CreateReservationHandler handler = new CreateReservationHandler(QUEUE, message -> {
        sent.add(message);
        return SendMessageResponse.builder().messageId("sqs-123").build();
    });

    private static ReservationRequest signed(String id, String sub, Leg... legs) {
        var unsigned = new ReservationRequest(1, id, sub, null, PASSENGERS, List.of(legs));
        return new ReservationRequest(1, id, sub, RequestHashUtils.generateHashHex(unsigned), unsigned.passengers(),
                unsigned.legs());
    }

    // 결제 Lambda의 직접 호출과 동일하게 UTF-8 JSON을 전달하고 응답 객체를 읽는다.
    private static Map<?, ?> invoke(CreateReservationHandler target, String json) throws IOException {
        var output = new ByteArrayOutputStream();
        target.handleRequest(new ByteArrayInputStream(json.getBytes(UTF_8)), output, null);
        return JsonUtils.fromJson(output.toString(UTF_8), Map.class);
    }

    private static void assertFailed(Map<?, ?> result, String code) {
        assertEquals("FAILED", result.get("status"));
        var error = assertInstanceOf(Map.class, result.get("error"));
        assertEquals(code, error.get("code"));
        assertFalse(assertInstanceOf(String.class, error.get("message")).isBlank());
        assertFalse(result.containsKey("message_id"));
    }

    @Test
    void sendsRoundTripAsOneMessageAndReturnsReceipt() throws IOException {
        var request = signed("req-1", "user-a", OUTBOUND, INBOUND);
        var result = invoke(handler, JsonUtils.toJson(request));
        assertEquals(Map.of("request_id", "req-1", "status", "ACCEPTED", "message_id", "sqs-123"), result);
        assertEquals(1, sent.size());
        var message = sent.getFirst();
        assertEquals(QUEUE, message.queueUrl());
        assertEquals(request, JsonUtils.fromJson(message.messageBody(), ReservationRequest.class));
        assertEquals("fc95297aa4f56781f0decb7d4bf59b1447f09b3611039b80188b1c6beb03ee6a", message.messageGroupId());
        assertEquals("1a5517ca2a5bb3f2481462f562bf305ebcaa1a59e0c7a8812ebfa08042a5cee7",
                message.messageDeduplicationId());
        var body = JsonUtils.fromJson(message.messageBody(), Map.class);
        assertEquals(request.requestHash(), body.get("request_hash"));
        assertEquals("user-a", body.get("cognito_sub"));
        assertFalse(body.containsKey("confirmation_token"));
    }

    @Test
    void keepsFifoIdsOnRetryAndSeparatesRequestsAndOwners() throws IOException {
        String json = JsonUtils.toJson(signed("req-1", "user-a", OUTBOUND));
        invoke(handler, json);
        invoke(handler, json);
        invoke(handler, JsonUtils.toJson(signed("req-2", "user-a", OUTBOUND)));
        invoke(handler, JsonUtils.toJson(signed("req-1", "user-b", OUTBOUND)));
        assertEquals(4, sent.size());
        var first = sent.getFirst();
        assertEquals(first.messageGroupId(), sent.get(1).messageGroupId());
        assertEquals(first.messageDeduplicationId(), sent.get(1).messageDeduplicationId());
        assertEquals(first.messageGroupId(), sent.get(2).messageGroupId());
        assertNotEquals(first.messageDeduplicationId(), sent.get(2).messageDeduplicationId());
        assertNotEquals(first.messageGroupId(), sent.get(3).messageGroupId());
        assertNotEquals(first.messageDeduplicationId(), sent.get(3).messageDeduplicationId());
    }

    @Test
    void rejectsMalformedInputAndLegacyGatewayEvents() throws IOException {
        for (String json : List.of("", "{", "null", "{}", "{\"body\":\"{}\",\"requestContext\":{}}")) {
            assertFailed(invoke(handler, json), "INVALID_INPUT");
        }
        assertTrue(sent.isEmpty());
    }

    @Test
    void rejectsMissingOrMalformedHash() throws IOException {
        var unsigned = new ReservationRequest(1, "req-1", "user-a", null, PASSENGERS, List.of(OUTBOUND));
        assertFailed(invoke(handler, JsonUtils.toJson(unsigned)), "INVALID_INPUT");
        var request = signed("req-1", "user-a", OUTBOUND);
        String json = JsonUtils.toJson(request);
        for (String hash : List.of("", "0".repeat(63), "A".repeat(64), "z".repeat(64))) {
            assertFailed(invoke(handler, json.replace(request.requestHash(), hash)), "INVALID_INPUT");
        }
        assertTrue(sent.isEmpty());
    }

    @Test
    void rejectsModifiedSeatsWithoutReplacingReceivedHash() throws IOException {
        String json = JsonUtils.toJson(signed("req-1", "user-a", OUTBOUND));
        var result = invoke(handler, json.replace("12A", "12C"));
        assertFailed(result, "REQUEST_HASH_MISMATCH");
        assertEquals("req-1", result.get("request_id"));
        assertTrue(sent.isEmpty());
    }

    @Test
    void rejectsDuplicateSeatsAndInvalidIdentifiersBeforeSending() throws IOException {
        String json = JsonUtils.toJson(signed("req-1", "user-a", OUTBOUND, INBOUND));
        for (String invalid : List.of(json.replace("12B", "12a"),
                json.replaceFirst("\"flight_id\"\\s*:\\s*1002", "\"flight_id\":1001"),
                json.replaceFirst("\"flight_id\"\\s*:\\s*1001", "\"flight_id\":0"),
                json.replaceFirst("\"schema_version\"\\s*:\\s*1", "\"schema_version\":2"),
                json.replace("req-1", "x".repeat(65)), json.replace("user-a", " "))) {
            assertFailed(invoke(handler, invalid), "INVALID_INPUT");
        }
        assertTrue(sent.isEmpty());
    }

    @Test
    void rejectsMissingAndDuplicatePassengerAssignments() throws IOException {
        // DTO 생성자에서 거부하는 조합도 검사할 수 있도록 수신 JSON을 직접 구성한다.
        String json = """
                {"schema_version":1,"request_id":"req-1","cognito_sub":"user-a","request_hash":"%s",
                 "passengers":[{"passenger_ref":1,"family_name":"김","given_name":"하늘"},
                               {"passenger_ref":2,"family_name":"이","given_name":"바다"}],
                 "legs":[{"flight_id":1001,"assignments":[{"passenger_ref":1,"seat_no":"12A"},
                                                          {"passenger_ref":2,"seat_no":"12B"}]},
                         {"flight_id":1002,"assignments":[{"passenger_ref":1,"seat_no":"1A"}%s]}]}
                """;
        for (String other : List.of("", ",{\"passenger_ref\":1,\"seat_no\":\"1B\"}",
                ",{\"passenger_ref\":3,\"seat_no\":\"1B\"}")) {
            assertFailed(invoke(handler, json.formatted("0".repeat(64), other)), "INVALID_INPUT");
        }
        assertTrue(sent.isEmpty());
    }

    @Test
    void rejectsPassengerReferenceOutsideDatabaseRange() throws IOException {
        String json = JsonUtils.toJson(signed("req-1", "user-a", OUTBOUND));
        for (int invalidRef : List.of(0, 65536)) {
            String invalid = json.replaceAll("\"passenger_ref\"\\s*:\\s*1", "\"passenger_ref\":" + invalidRef);
            assertFailed(invoke(handler, invalid), "INVALID_INPUT");
        }
        assertTrue(sent.isEmpty());
    }

    @Test
    void failsWithoutQueueUrl() throws IOException {
        var missingQueue = new CreateReservationHandler(null, message -> fail("큐 URL 없이 전송 시도"));
        var result = invoke(missingQueue, JsonUtils.toJson(signed("req-1", "user-a", OUTBOUND)));
        assertFailed(result, "QUEUE_SEND_FAILED");
    }

    @Test
    void doesNotAcceptAnEmptyMessageId() throws IOException {
        var noReceipt = new CreateReservationHandler(QUEUE,
                message -> SendMessageResponse.builder().messageId(" ").build());
        assertFailed(invoke(noReceipt, JsonUtils.toJson(signed("req-1", "user-a", OUTBOUND))), "QUEUE_SEND_FAILED");
    }

    @Test
    void hidesQueueExceptionDetailsAndKeepsRequestId() throws IOException {
        var unavailable = new CreateReservationHandler(QUEUE, message -> {
            throw new IllegalStateException("private-queue-details");
        });
        var result = invoke(unavailable, JsonUtils.toJson(signed("req-1", "user-a", OUTBOUND)));
        assertEquals("req-1", result.get("request_id"));
        assertFailed(result, "QUEUE_SEND_FAILED");
        assertFalse(result.toString().contains("private-queue-details"));
    }
}
