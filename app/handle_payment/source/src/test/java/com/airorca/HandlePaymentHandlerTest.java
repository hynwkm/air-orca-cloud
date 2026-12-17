package com.airorca;

import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.Test;

import com.airorca.HandlePaymentHandler.PaymentInput;
import static com.airorca.HandlePaymentHandler.signedRequest;
import static com.airorca.HandlePaymentHandler.valid;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;

class HandlePaymentHandlerTest {

    private final List<Passenger> passengers = List.of(new Passenger(1, "김", "하늘"), new Passenger(2, "이", "바다"));
    private final Assignment first = new Assignment(1, "12A");
    private final Assignment second = new Assignment(2, "12B");
    private final Leg outbound = new Leg(1001, List.of(first, second));

    private PaymentInput input(Leg... legs) {
        return new PaymentInput("req-1", "APPROVE", passengers, List.of(legs));
    }

    @Test
    void acceptsOneWayAndRoundTrip() {
        assertTrue(valid(input(outbound)));
        assertTrue(valid(input(outbound, new Leg(1002, List.of(second, first)))));
    }

    @Test
    void rejectsInvalidAssignments() {
        assertFalse(valid(input(outbound, outbound)));
        assertFalse(valid(input(outbound, new Leg(1002, List.of(first)))));
        assertThrows(IllegalArgumentException.class, () -> new Leg(1, List.of(first, new Assignment(2, "12a "))));
        assertThrows(IllegalArgumentException.class, () -> new Leg(1, List.of(first, new Assignment(1, "12B"))));
        assertFalse(valid(input(new Leg(1, List.of(first, new Assignment(3, "12B"))))));
        assertFalse(valid(new PaymentInput("req-1", "CARD", passengers, List.of(outbound))));
    }

    @Test
    void rejectsInvalidPassengersAndIds() {
        assertFalse(valid(new PaymentInput("x".repeat(65), "APPROVE", passengers, List.of(outbound))));
        assertFalse(valid(new PaymentInput("r", "APPROVE", List.of(passengers.getFirst(), passengers.getFirst()),
                List.of(outbound))));
        assertFalse(valid(new PaymentInput("r", "APPROVE", List.of(), List.of(outbound))));
    }

    @Test
    void bindsHashToAuthenticatedUser() {
        var request = signedRequest(input(outbound), "user-a");
        assertEquals("user-a", request.cognitoSub());
        assertTrue(request.requestHash().matches("[0-9a-f]{64}"));
        assertNotEquals(request.requestHash(), signedRequest(input(outbound), "user-b").requestHash());
    }
}
