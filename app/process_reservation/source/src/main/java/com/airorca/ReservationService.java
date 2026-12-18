package com.airorca;

import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Savepoint;
import java.util.Objects;

import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.dto.ReservationResult;
import com.airorca.exception.SeatConflictException;

public final class ReservationService {

    private final ReservationRepository repository;

    public ReservationService() {
        this(new ReservationRepository());
    }

    ReservationService(ReservationRepository repository) {
        this.repository = Objects.requireNonNull(repository, "repository");
    }

    void process(ReservationEvent event) throws SQLException {
        Objects.requireNonNull(event, "event");

        ReservationRequest request = Objects.requireNonNull(
                event.reservation(), "reservation"
        );

        try (Connection db = repository.openConnection()) {
            db.setAutoCommit(false);

            try {
                String status = repository.createOrLockBooking(db, event);

                if (event.eventType() == ReservationEvent.EventType.RESERVATION_REQUESTED) {
                    processReservationRequest(db, request, status);
                } else if (event.eventType() == ReservationEvent.EventType.PAYMENT_SUCCEEDED) {
                    processPaymentSuccess(db, request, status);
                } else {
                    throw new SQLException("Unsupported reservation event type.");
                }

                db.commit();

            } catch (SQLException | RuntimeException failure) {
                rollbackOnFailure(db, failure);
                throw failure;
            }
        }
    }

    private void processReservationRequest(
            Connection db,
            ReservationRequest request,
            String status)
            throws SQLException {

        switch (status) {
            case "PAYMENT_PENDING", "CONFIRMED", "SEAT_CONFLICT", "EXPIRED", "FAILED" -> {
                return;
            }
            case "PENDING" -> {
                // Continue with initial reservation processing.
            }
            default ->
                throw new SQLException("Unexpected booking status.");
        }

        Savepoint reservationStart = db.setSavepoint();

        try {
            boolean seatsHeld = processPending(db, request);

            if (seatsHeld) {
                repository.updateBookingStatus(
                        db, request, "PAYMENT_PENDING"
                );
            }

        } catch (SeatConflictException conflict) {
            db.rollback(reservationStart);
            repository.updateBookingStatus(
                    db, request, "SEAT_CONFLICT"
            );
        }
    }

    private void processPaymentSuccess(
            Connection db,
            ReservationRequest request,
            String status)
            throws SQLException {

        switch (status) {
            case "CONFIRMED", "SEAT_CONFLICT", "EXPIRED", "FAILED" -> {
                return;
            }
            case "PAYMENT_PENDING" -> {
                // Continue with reservation confirmation.
            }
            default ->
                throw new SQLException("Unexpected booking status.");
        }

        // Verify that all temporary holds still belong to this request.
        if (!repository.verifySeatHolds(db, request)) {
            repository.deleteSeatHolds(db, request);
            repository.expireBooking(db, request);
            return;
        }

        // Retrieve the held seats and their current fares.
        var seats = repository.getHeldSeats(db, request);

        if (seats.size() != request.passengers().size() * request.legs().size()) {
            throw new SQLException("Unexpected held seat count.");
        }

        Savepoint paymentStart = db.setSavepoint();

        try {
            ReservationResult result = repository.insertReservation(
                    db, request
            );

            repository.insertItems(
                    db, result.reservationId(), seats
            );

            repository.insertOperationLog(
                    db, request, result, seats
            );

            repository.deleteSeatHolds(db, request);

            repository.updateBooking(db, request, result);

        } catch (SeatConflictException conflict) {
            db.rollback(paymentStart);

            repository.deleteSeatHolds(db, request);

            repository.updateBooking(
                    db,
                    request,
                    ReservationResult.seatConflict(request.requestId())
            );
        }
    }

    private boolean processPending(
            Connection db,
            ReservationRequest request)
            throws SQLException, SeatConflictException {

        if (!repository.lockFlights(db, request)) {
            repository.updateBookingStatus(db, request, "FAILED");
            return false;
        }

        var seats = repository.lockSeats(db, request);

        repository.insertSeatHolds(db, request, seats);
        return true;
    }

    private static void rollbackOnFailure(
            Connection db, Throwable failure) {

        try {
            db.rollback();
        } catch (SQLException | RuntimeException rollbackFailure) {
            if (failure != rollbackFailure) {
                failure.addSuppressed(rollbackFailure);
            }
        }
    }
}
