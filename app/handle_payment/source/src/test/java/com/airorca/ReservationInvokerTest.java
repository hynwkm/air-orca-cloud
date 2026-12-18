package com.airorca;

import java.lang.reflect.Proxy;
import java.util.List;
import java.util.concurrent.atomic.AtomicReference;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.Test;

import com.airorca.common.JsonUtils;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;

import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;
import software.amazon.awssdk.services.sqs.model.SendMessageResponse;
import software.amazon.awssdk.services.sqs.model.SqsException;

class ReservationInvokerTest {

    private static final String QUEUE_URL
            = "https://sqs.ap-northeast-2.amazonaws.com/123456789012/airline-reservation-queue.fifo";

    private static final ReservationRequest RESERVATION
            = new ReservationRequest(
                    1,
                    "req-1",
                    "user-a",
                    "a".repeat(64),
                    List.of(new Passenger(1, "김", "하늘")),
                    List.of(new Leg(1001, List.of(new Assignment(1, "12A"))))
            );

    private static ReservationEvent event() {
        return new ReservationEvent(
                ReservationEvent.EventType.PAYMENT_SUCCEEDED,
                "req-1",
                "user-a",
                RESERVATION.requestHash(),
                "b".repeat(64),
                RESERVATION
        );
    }

    private static SqsClient mockSqs(
            AtomicReference<SendMessageRequest> captured,
            boolean fail) {

        return (SqsClient) Proxy.newProxyInstance(
                SqsClient.class.getClassLoader(),
                new Class<?>[]{SqsClient.class},
                (proxy, method, args) -> {
                    if (method.getName().equals("sendMessage")
                    && args != null
                    && args[0] instanceof SendMessageRequest request) {

                        captured.set(request);

                        if (fail) {
                            throw SqsException.builder()
                                    .message("SQS unavailable")
                                    .build();
                        }

                        return SendMessageResponse.builder()
                                .messageId("sqs-123")
                                .build();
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
                }
        );
    }

    @Test
    void sendsPaymentSuccessEventToFifoQueue() {
        var captured = new AtomicReference<SendMessageRequest>();
        var invoker = new ReservationInvoker(
                mockSqs(captured, false),
                QUEUE_URL
        );

        assertTrue(invoker.submit(event()));

        SendMessageRequest sent = captured.get();

        assertEquals(QUEUE_URL, sent.queueUrl());
        assertEquals(JsonUtils.toJson(event()), sent.messageBody());
        assertEquals(64, sent.messageGroupId().length());
        assertEquals(64, sent.messageDeduplicationId().length());
    }

    @Test
    void rejectsOtherEventTypes() {
        var captured = new AtomicReference<SendMessageRequest>();
        var invoker = new ReservationInvoker(
                mockSqs(captured, false),
                QUEUE_URL
        );

        var reservationEvent = new ReservationEvent(
                ReservationEvent.EventType.RESERVATION_REQUESTED,
                "req-1",
                "user-a",
                RESERVATION.requestHash(),
                "b".repeat(64),
                RESERVATION
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> invoker.submit(reservationEvent)
        );

        assertTrue(captured.get() == null);
    }

    @Test
    void returnsFalseWhenSqsSendFails() {
        var captured = new AtomicReference<SendMessageRequest>();
        var invoker = new ReservationInvoker(
                mockSqs(captured, true),
                QUEUE_URL
        );

        assertFalse(invoker.submit(event()));
    }

    @Test
    void rejectsMissingQueueConfiguration() {
        var captured = new AtomicReference<SendMessageRequest>();
        SqsClient sqs = mockSqs(captured, false);

        assertThrows(
                IllegalStateException.class,
                () -> new ReservationInvoker(sqs, null)
        );

        assertThrows(
                IllegalStateException.class,
                () -> new ReservationInvoker(sqs, " ")
        );
    }
}
