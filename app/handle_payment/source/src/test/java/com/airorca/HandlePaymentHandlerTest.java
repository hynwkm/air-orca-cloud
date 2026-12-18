package com.airorca;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import org.junit.jupiter.api.Test;

import com.airorca.HandlePaymentHandler.PaymentInput;

class HandlePaymentHandlerTest {

    private static final String VALID_TOKEN
            = "A".repeat(43);

    private PaymentInput input(String requestId, String token, String outcome) {
        return new PaymentInput(requestId, token, outcome);
    }

    @Test
    void acceptsValidPaymentInputs() {
        assertTrue(HandlePaymentHandler.valid(
                input("req-1", VALID_TOKEN, "APPROVE")
        ));

        assertTrue(HandlePaymentHandler.valid(
                input("req-1", VALID_TOKEN, "DECLINE")
        ));

        assertTrue(HandlePaymentHandler.valid(
                input("req-1", VALID_TOKEN, "CANCEL")
        ));
    }

    @Test
    void rejectsNullInput() {
        assertFalse(HandlePaymentHandler.valid(null));
    }

    @Test
    void rejectsInvalidRequestIds() {
        assertFalse(HandlePaymentHandler.valid(
                input(null, VALID_TOKEN, "APPROVE")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("", VALID_TOKEN, "APPROVE")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("x".repeat(65), VALID_TOKEN, "APPROVE")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("req\0-1", VALID_TOKEN, "APPROVE")
        ));
    }

    @Test
    void rejectsInvalidConfirmationTokens() {
        assertFalse(HandlePaymentHandler.valid(
                input("req-1", null, "APPROVE")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("req-1", "", "APPROVE")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("req-1", "short-token", "APPROVE")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("req-1", "A".repeat(42), "APPROVE")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("req-1", "A".repeat(44), "APPROVE")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("req-1", "A".repeat(42) + "!", "APPROVE")
        ));
    }

    @Test
    void rejectsInvalidPaymentOutcomes() {
        assertFalse(HandlePaymentHandler.valid(
                input("req-1", VALID_TOKEN, null)
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("req-1", VALID_TOKEN, "CARD")
        ));

        assertFalse(HandlePaymentHandler.valid(
                input("req-1", VALID_TOKEN, "approve")
        ));
    }
}
