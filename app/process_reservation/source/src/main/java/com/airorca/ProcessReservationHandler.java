package com.airorca;

import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationRequest;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.SQSEvent;

import java.sql.SQLException;
import java.util.Objects;
import java.util.TreeSet;

public final class ProcessReservationHandler
        implements RequestHandler<SQSEvent, Void> {

    private static final int MAX_PASSENGER_REF = 65535;

    @FunctionalInterface
    interface ReservationProcessor {

        void process(ReservationEvent event) throws SQLException;
    }

    private final ReservationProcessor processor;

    public ProcessReservationHandler() {
        this(new ReservationService()::process);
    }

    ProcessReservationHandler(ReservationProcessor processor) {
        this.processor = Objects.requireNonNull(processor, "processor");
    }

    @Override
    public Void handleRequest(SQSEvent event, Context context) {

        if (event == null || event.getRecords() == null
                || event.getRecords().isEmpty()) {

            throw failure(context, "INVALID_SQS_EVENT");
        }

        for (SQSEvent.SQSMessage message : event.getRecords()) {

            ReservationEvent reservationEvent = readEvent(message, context);

            try {
                processor.process(reservationEvent);

            } catch (SQLException | RuntimeException processingFailure) {

                if (context != null && context.getLogger() != null) {
                    context.getLogger().log(
                            "RESERVATION_PROCESSING_ERROR: "
                            + processingFailure
                            + "\n"
                    );
                }

                throw failure(context, "RESERVATION_PROCESSING_ERROR");
            }

            log(context, "RESERVATION_PROCESSING_COMPLETED");
        }

        return null;
    }

    private ReservationEvent readEvent(
            SQSEvent.SQSMessage message, Context context) {

        if (message == null || message.getBody() == null
                || message.getBody().isBlank()) {

            throw failure(context, "INVALID_MESSAGE_BODY");
        }

        ReservationEvent event;

        try {
            event = JsonUtils.fromJson(
                    message.getBody(), ReservationEvent.class
            );

            validateEvent(event);

        } catch (RuntimeException invalidInput) {

            throw failure(context, "INVALID_RESERVATION_EVENT");
        }

        ReservationRequest request = event.reservation();

        boolean validHash;

        try {
            validHash = RequestHashUtils.verifyHash(
                    request, request.requestHash()
            );

        } catch (RuntimeException hashFailure) {

            throw failure(context, "REQUEST_HASH_VERIFICATION_ERROR");
        }

        if (!validHash) {
            throw failure(context, "REQUEST_HASH_MISMATCH");
        }

        return event;
    }

    private static void validateEvent(ReservationEvent event) {

        if (event == null
                || (event.eventType() != ReservationEvent.EventType.RESERVATION_REQUESTED
                && event.eventType() != ReservationEvent.EventType.PAYMENT_SUCCEEDED)
                || event.requestId() == null
                || event.cognitoSub() == null
                || event.requestHash() == null
                || !event.requestHash().matches("[0-9a-f]{64}")
                || event.confirmationTokenHash() == null
                || !event.confirmationTokenHash().matches("[0-9a-f]{64}")) {

            throw new IllegalArgumentException("Invalid reservation event.");
        }

        ReservationRequest request = Objects.requireNonNull(
                event.reservation(), "reservation"
        );

        // 이벤트와 내부 예약 데이터의 식별 정보가 일치하는지 확인한다.
        if (!event.requestId().equals(request.requestId())
                || !event.cognitoSub().equals(request.cognitoSub())
                || !event.requestHash().equals(request.requestHash())) {

            throw new IllegalArgumentException("Reservation identity mismatch.");
        }

        validateRequest(request);
    }

    private static void validateRequest(ReservationRequest request) {

        if (request.schemaVersion() != 1
                || request.requestHash() == null
                || !request.requestHash().matches("[0-9a-f]{64}")) {

            throw new IllegalArgumentException("Invalid reservation metadata.");
        }

        validateNoNul(request.requestId());
        validateNoNul(request.cognitoSub());

        for (var passenger : request.passengers()) {

            validatePassengerRef(passenger.passengerRef());
            validateNoNul(passenger.familyName());
            validateNoNul(passenger.givenName());
        }

        for (var leg : request.legs()) {

            var seats = new TreeSet<String>(
                    String.CASE_INSENSITIVE_ORDER
            );

            for (var assignment : leg.assignments()) {

                validatePassengerRef(assignment.passengerRef());
                validateNoNul(assignment.seatNo());

                if (!seats.add(assignment.seatNo())) {
                    throw new IllegalArgumentException(
                            "Duplicate seat assignment."
                    );
                }
            }
        }
    }

    private static void validatePassengerRef(int passengerRef) {

        if (passengerRef < 1 || passengerRef > MAX_PASSENGER_REF) {
            throw new IllegalArgumentException(
                    "Invalid passenger reference."
            );
        }
    }

    private static void validateNoNul(String value) {

        if (value == null || value.indexOf('\0') >= 0) {
            throw new IllegalArgumentException("Invalid text field.");
        }
    }

    private static IllegalStateException failure(
            Context context, String code) {

        log(context, code);
        return new IllegalStateException(code);
    }

    private static void log(Context context, String code) {

        if (context != null && context.getLogger() != null) {
            context.getLogger().log(code + "\n");
        }
    }
}
