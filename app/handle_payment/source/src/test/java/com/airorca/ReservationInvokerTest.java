package com.airorca;

import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.fail;
import org.junit.jupiter.api.Test;

import com.airorca.common.JsonUtils;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;

import software.amazon.awssdk.core.SdkBytes;
import software.amazon.awssdk.services.lambda.model.InvocationType;
import software.amazon.awssdk.services.lambda.model.InvokeResponse;

class ReservationInvokerTest {

    private static final String FUNCTION = "test-create-reservation";
    private static final String RECEIPT = """
            {"request_id":"req-1","status":"ACCEPTED","message_id":"sqs-123"}
            """;
    private final ReservationRequest request = new ReservationRequest(1, "req-1", "user-a", "a".repeat(64),
            List.of(new Passenger(1, "김", "하늘")), List.of(new Leg(1001, List.of(new Assignment(1, "12A")))));

    @Test
    void invokesSynchronouslyWithOnlyTheReservationRequest() {
        // 실제 AWS 호출 없이 직렬화된 본문과 호출 방식을 확인한다.
        var invoker = new ReservationInvoker(FUNCTION, input -> {
            assertEquals(FUNCTION, input.functionName());
            assertEquals(InvocationType.REQUEST_RESPONSE, input.invocationType());
            String json = input.payload().asUtf8String();
            assertEquals(request, JsonUtils.fromJson(json, ReservationRequest.class));
            var body = JsonUtils.fromJson(json, Map.class);
            assertEquals("req-1", body.get("request_id"));
            assertEquals(request.requestHash(), body.get("request_hash"));
            assertFalse(body.containsKey("confirmation_token"));
            assertFalse(body.containsKey("outcome"));
            return InvokeResponse.builder().statusCode(200).payload(SdkBytes.fromUtf8String(RECEIPT)).build();
        });
        assertTrue(invoker.submit(request));
    }

    @Test
    void rejectsMissingConfigurationWithoutInvoking() {
        for (String name : new String[]{null, " ", ""}) {
            var invoker = new ReservationInvoker(name, input -> fail("호출 대상이 없는 상태에서 전송 시도"));
            assertFalse(invoker.submit(request));
        }
    }

    @Test
    void rejectsInvokeFailuresEvenWithAnAcceptedPayload() {
        var payload = SdkBytes.fromUtf8String(RECEIPT);
        for (var response : List.of(
                InvokeResponse.builder().statusCode(200).functionError("Unhandled").payload(payload).build(),
                InvokeResponse.builder().statusCode(202).payload(payload).build(),
                InvokeResponse.builder().statusCode(200).build())) {
            assertFalse(new ReservationInvoker(FUNCTION, input -> response).submit(request));
        }
        assertFalse(new ReservationInvoker(FUNCTION, input -> {
            throw new IllegalStateException("전송 응답 유실");
        }).submit(request));
    }

    @Test
    void requiresMatchingSuccessfulReceiptAndNonemptyStringMessageId() {
        for (String json : List.of("null", "{", "{}", RECEIPT.replace("req-1", "req-2"),
                RECEIPT.replace("ACCEPTED", "FAILED"), RECEIPT.replace("sqs-123", "  "),
                RECEIPT.replace("\"sqs-123\"", "123"), "{\"request_id\":\"req-1\",\"status\":\"ACCEPTED\"}",
                "{\"request_id\":\"req-1\",\"status\":\"FAILED\",\"error\":{\"code\":\"QUEUE_SEND_FAILED\"}}")) {
            var response = InvokeResponse.builder().statusCode(200).payload(SdkBytes.fromUtf8String(json)).build();
            assertFalse(new ReservationInvoker(FUNCTION, input -> response).submit(request));
        }
    }
}
