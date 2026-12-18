package com.airorca;

import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;

import com.airorca.common.DatabaseConnection;
import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationRequest;

class BookingRepository {

    record Booking(String requestId, String status, Long reservationId, String pnr) {}

    record PaymentBooking(Booking booking, ReservationEvent event) {}

    static class HashMismatchException extends Exception {
    }

    @FunctionalInterface
    interface ConnectionProvider {

        Connection open() throws SQLException;
    }

    // All seats share one deadline. Until the scheduled cleanup commits, report
    // expiry immediately on both routes, including when seats were reclaimed.
    private static final String BOOKING_QUERY = """
        SELECT b.cognito_sub, b.request_id, b.request_hash,
               %s b.confirmation_token_hash, b.reservation_id,
               CASE WHEN b.status = 'PAYMENT_PENDING' AND NOT EXISTS (
                   SELECT 1 FROM seat_hold h
                   WHERE h.cognito_sub = b.cognito_sub AND h.request_id = b.request_id
                     AND h.expires_at > CURRENT_TIMESTAMP
               ) THEN 'EXPIRED' ELSE b.status END AS status,
               r.cognito_sub AS reservation_owner, r.pnr
        FROM booking_request b
        LEFT JOIN reservation r ON r.reservation_id = b.reservation_id
                               AND r.cognito_sub = b.cognito_sub
        WHERE b.cognito_sub = ?
        """;

    private static final String LOOKUP = BOOKING_QUERY.formatted("");
    private static final String PAYMENT_LOOKUP = BOOKING_QUERY.formatted("b.request_data,")
            + " AND b.request_id = ?";

    private static final String RESERVATIONS = """
        SELECT r.reservation_id, r.cognito_sub, r.pnr, r.status,
               f.flight_id, f.flight_no, f.origin_code, f.destination_code,
               f.departure_local_date, ri.seat_no
        FROM reservation r
        LEFT JOIN reservation_item ri ON ri.reservation_id = r.reservation_id
        LEFT JOIN flight f ON f.flight_id = ri.flight_id
        WHERE r.cognito_sub = ?
        ORDER BY r.created_at DESC, r.reservation_id DESC,
                 f.departure_at_utc, f.flight_id, ri.passenger_ref
        """;

    private final ConnectionProvider connections;

    BookingRepository() {
        this(DatabaseConnection::getConnection);
    }

    BookingRepository(ConnectionProvider connections) {
        this.connections = connections;
    }

    PaymentBooking findForPayment(String sub, String requestId, byte[] tokenHash)
            throws SQLException, HashMismatchException {

        try (Connection db = connections.open(); var select = db.prepareStatement(PAYMENT_LOOKUP)) {

            select.setString(1, sub);
            select.setString(2, requestId);

            try (var rows = select.executeQuery()) {
                if (!rows.next()) {
                    return null;
                }

                byte[] storedTokenHash = rows.getBytes("confirmation_token_hash");

                if (storedTokenHash == null
                        || !MessageDigest.isEqual(tokenHash, storedTokenHash)) {
                    return null;
                }

                if (!sub.equals(rows.getString("cognito_sub"))
                        || !requestId.equals(rows.getString("request_id"))) {
                    return null;
                }

                byte[] storedRequestHash = rows.getBytes("request_hash");
                ReservationRequest request;

                try {
                    request = JsonUtils.fromJson(
                            rows.getString("request_data"),
                            ReservationRequest.class
                    );
                } catch (RuntimeException malformedRequest) {
                    throw new SQLException("Invalid stored reservation request", malformedRequest);
                }

                if (request == null
                        || !sub.equals(request.cognitoSub())
                        || !requestId.equals(request.requestId())
                        || request.requestHash() == null
                        || !MessageDigest.isEqual(
                                storedRequestHash,
                                RequestHashUtils.hexToBytes(request.requestHash())
                        )
                        || !RequestHashUtils.verifyHash(
                                request,
                                HexFormat.of().formatHex(storedRequestHash)
                        )) {
                    throw new HashMismatchException();
                }

                Booking booking = readBooking(rows);

                ReservationEvent event = new ReservationEvent(
                        ReservationEvent.EventType.PAYMENT_SUCCEEDED,
                        requestId,
                        sub,
                        HexFormat.of().formatHex(storedRequestHash),
                        HexFormat.of().formatHex(storedTokenHash),
                        request
                );

                return new PaymentBooking(booking, event);
            }
        }
    }

    Booking find(String sub, byte[] tokenHash) throws SQLException {
        try (Connection db = connections.open(); var select = db.prepareStatement(
                LOOKUP + " AND b.confirmation_token_hash = ?"
        )) {

            select.setString(1, sub);
            select.setBytes(2, tokenHash);

            try (var rows = select.executeQuery()) {
                if (!rows.next() || !sub.equals(rows.getString("cognito_sub"))) {
                    return null;
                }

                return readBooking(rows);
            }
        }
    }

    private static Booking readBooking(ResultSet rows) throws SQLException {
        String id = rows.getString("request_id");
        String status = rows.getString("status");

        if (!"CONFIRMED".equals(status)) {
            return new Booking(id, status, null, null);
        }

        long reservationId = rows.getLong("reservation_id");
        String pnr = rows.getString("pnr");

        if (reservationId <= 0 || pnr == null || pnr.length() != 6
                || !rows.getString("cognito_sub").equals(rows.getString("reservation_owner"))) {
            throw new SQLException("Invalid confirmed booking");
        }

        return new Booking(id, status, reservationId, pnr);
    }

    List<Map<String, Object>> list(String sub) throws SQLException {
        try (Connection db = connections.open(); var select = db.prepareStatement(RESERVATIONS)) {

            select.setString(1, sub);

            try (var rows = select.executeQuery()) {
                List<Map<String, Object>> reservations = new ArrayList<>();
                List<Map<String, Object>> legs = null;
                List<String> seats = null;
                long previousReservation = 0;
                long previousFlight = 0;

                while (rows.next()) {
                    if (!sub.equals(rows.getString("cognito_sub"))) {
                        continue;
                    }

                    long reservationId = rows.getLong("reservation_id");

                    if (legs == null || reservationId != previousReservation) {
                        previousReservation = reservationId;
                        legs = new ArrayList<>();
                        seats = null;

                        reservations.add(Map.of(
                                "reservation_id", reservationId,
                                "pnr", rows.getString("pnr"),
                                "status", rows.getString("status"),
                                "legs", legs
                        ));
                    }

                    long flightId = rows.getLong("flight_id");

                    if (rows.wasNull()) {
                        continue;
                    }

                    if (seats == null || flightId != previousFlight) {
                        previousFlight = flightId;
                        seats = new ArrayList<>();

                        legs.add(Map.of(
                                "flight_id", flightId,
                                "number", rows.getString("flight_no"),
                                "from", rows.getString("origin_code"),
                                "to", rows.getString("destination_code"),
                                "date", rows.getString("departure_local_date"),
                                "seats", seats
                        ));
                    }

                    String seat = rows.getString("seat_no");

                    if (seat != null) {
                        seats.add(seat);
                    }
                }

                return reservations;
            }
        }
    }
}
