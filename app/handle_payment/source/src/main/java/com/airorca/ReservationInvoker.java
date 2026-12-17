package com.airorca;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;

import com.airorca.common.JsonUtils;
import com.airorca.common.dto.ReservationEvent;

import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;
import software.amazon.awssdk.services.sqs.model.SqsException;

class ReservationInvoker {

    private final SqsClient sqs;
    private final String queueUrl;

    ReservationInvoker() {
        this(SqsClient.create(), System.getenv("RESERVATION_QUEUE_URL"));
    }

    ReservationInvoker(SqsClient sqs, String queueUrl) {
        this.sqs = sqs;
        this.queueUrl = queueUrl;

        if (queueUrl == null || queueUrl.isBlank()) {
            throw new IllegalStateException(
                    "RESERVATION_QUEUE_URL environment variable is required"
            );
        }
    }

    boolean submit(ReservationEvent event) {
        if (event.eventType() != ReservationEvent.EventType.PAYMENT_SUCCEEDED) {
            throw new IllegalArgumentException(
                    "Only PAYMENT_SUCCEEDED events can be published"
            );
        }

        String messageGroupId = sha256(
                event.cognitoSub() + "\0" + event.requestId()
        );

        String deduplicationId = sha256(
                event.eventType().name()
                + "\0" + event.cognitoSub()
                + "\0" + event.requestId()
        );

        String messageBody = JsonUtils.toJson(event);

        try {
            sqs.sendMessage(SendMessageRequest.builder()
                    .queueUrl(queueUrl)
                    .messageBody(messageBody)
                    .messageGroupId(messageGroupId)
                    .messageDeduplicationId(deduplicationId)
                    .build());

            return true;
        } catch (SqsException e) {
            return false;
        }
    }

    private static String sha256(String value) {
        try {
            byte[] hash = MessageDigest.getInstance("SHA-256")
                    .digest(value.getBytes(StandardCharsets.UTF_8));

            return HexFormat.of().formatHex(hash);
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 is unavailable", e);
        }
    }
}
