package com.airorca;

import java.sql.SQLException;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.Test;

import com.airorca.BookingRepository.Booking;
import com.airorca.BookingRepository.HashMismatchException;
import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;

class BookingRepositoryTest extends BookingDatabaseFixture {

    private final byte[] tokenHash
            = HexFormat.of().parseHex("ab".repeat(32));

    private static ReservationRequest request(String owner, String id, String seat) {
        var passengers = List.of(new Passenger(1, "김", "하늘"));
        var legs = List.of(new Leg(1001, List.of(new Assignment(1, seat))));

        var unsigned = new ReservationRequest(1, id, owner, null, passengers, legs);

        return new ReservationRequest(
                1,
                id,
                owner,
                RequestHashUtils.generateHashHex(unsigned),
                passengers,
                legs
        );
    }

    private void insertBooking(ReservationRequest request, byte[] token) throws SQLException {
        try (var sql = fixture.prepareStatement("""
            INSERT INTO booking_request (
                cognito_sub, request_id, request_hash, request_data,
                confirmation_token_hash, status
            ) VALUES (?, ?, ?, ?, ?, ?)
            """)) {

            sql.setString(1, request.cognitoSub());
            sql.setString(2, request.requestId());
            sql.setBytes(3, HexFormat.of().parseHex(request.requestHash()));
            sql.setString(4, JsonUtils.toJson(request));
            sql.setBytes(5, token);
            sql.setString(6, "PAYMENT_PENDING");
            sql.executeUpdate();
        }
    }

    @Test
    void findsBookingForPaymentAndCreatesPaymentEvent() throws Exception {
        var request = request("owner", "req-1", "12A");
        insertBooking(request, tokenHash);

        var result = repository.findForPayment("owner", "req-1", tokenHash);

        assertNotNull(result);
        assertEquals(new Booking("req-1", "PAYMENT_PENDING", null, null), result.booking());

        ReservationEvent event = result.event();

        assertEquals(ReservationEvent.EventType.PAYMENT_SUCCEEDED, event.eventType());
        assertEquals("req-1", event.requestId());
        assertEquals("owner", event.cognitoSub());
        assertEquals(request.requestHash(), event.requestHash());
        assertEquals(HexFormat.of().formatHex(tokenHash), event.confirmationTokenHash());
        assertEquals(request, event.reservation());
    }

    @Test
    void rejectsUnknownRequestWrongOwnerAndWrongToken() throws Exception {
        var request = request("owner", "req-1", "12A");
        insertBooking(request, tokenHash);

        assertNull(repository.findForPayment("other", "req-1", tokenHash));
        assertNull(repository.findForPayment("owner", "unknown", tokenHash));
        assertNull(repository.findForPayment(
                "owner", "req-1", HexFormat.of().parseHex("cd".repeat(32))
        ));
    }

    @Test
    void rejectsStoredRequestWithTamperedHash() throws Exception {
        var request = request("owner", "req-1", "12A");
        insertBooking(request, tokenHash);

        try (var sql = fixture.prepareStatement(
                "UPDATE booking_request SET request_hash = ?")) {
            sql.setBytes(1, HexFormat.of().parseHex("cd".repeat(32)));
            sql.executeUpdate();
        }

        assertThrows(
                HashMismatchException.class,
                () -> repository.findForPayment("owner", "req-1", tokenHash)
        );
    }

    @Test
    void rejectsStoredRequestWithTamperedContents() throws Exception {
        var request = request("owner", "req-1", "12A");
        insertBooking(request, tokenHash);

        var tampered = request("owner", "req-1", "12B");

        try (var sql = fixture.prepareStatement(
                "UPDATE booking_request SET request_data = ?")) {
            sql.setString(1, JsonUtils.toJson(tampered));
            sql.executeUpdate();
        }

        assertThrows(
                HashMismatchException.class,
                () -> repository.findForPayment("owner", "req-1", tokenHash)
        );
    }

    @Test
    void findsOnlyConfirmedBookingWithMatchingToken() throws Exception {
        var request = request("owner", "req-1", "12A");
        insertBooking(request, tokenHash);

        assertEquals(
                new Booking("req-1", "PAYMENT_PENDING", null, null),
                repository.find("owner", tokenHash)
        );

        try (var sql = fixture.createStatement()) {
            sql.execute("""
                INSERT INTO reservation
                VALUES (7001, 'owner', 'A1B2C3', 'CONFIRMED', '2026-03-01')
                """);
            sql.execute("""
                UPDATE booking_request
                SET status = 'CONFIRMED', reservation_id = 7001
                """);
        }

        assertEquals(
                new Booking("req-1", "CONFIRMED", 7001L, "A1B2C3"),
                repository.find("owner", tokenHash)
        );

        assertNull(repository.find("other", tokenHash));
    }

    @Test
    void rejectsConfirmedBookingWithInvalidReservationOwner() throws Exception {
        var request = request("owner", "req-1", "12A");
        insertBooking(request, tokenHash);

        try (var sql = fixture.createStatement()) {
            sql.execute("""
                INSERT INTO reservation
                VALUES (7001, 'other', 'A1B2C3', 'CONFIRMED', '2026-03-01')
                """);
            sql.execute("""
                UPDATE booking_request
                SET status = 'CONFIRMED', reservation_id = 7001
                """);
        }

        assertThrows(
                SQLException.class,
                () -> repository.find("owner", tokenHash)
        );
    }

    @Test
    void listsOnlyOwnersReservationsInTravelOrder() throws Exception {
        try (var sql = fixture.createStatement()) {
            sql.execute("""
                INSERT INTO reservation VALUES
                    (1, 'owner', 'ABC123', 'PARTIALLY_CANCELLED', '2026-03-02'),
                    (2, 'owner', 'DEF456', 'CONFIRMED', '2026-03-01'),
                    (3, 'other', 'GHI789', 'CONFIRMED', '2026-03-03')
                """);

            sql.execute("""
                INSERT INTO flight VALUES
                    (101, 'AO101', 'CJU', 'GMP', '2026-04-05', '2026-04-04 23:00:00'),
                    (102, 'AO102', 'GMP', 'CJU', '2026-04-01', '2026-04-01 02:00:00')
                """);

            sql.execute("""
                INSERT INTO reservation_item VALUES
                    (1, 101, 1, NULL),
                    (1, 101, 2, NULL),
                    (1, 102, 2, '1A'),
                    (1, 102, 1, '3B'),
                    (2, 101, 1, '4C'),
                    (3, 101, 1, '5C')
                """);
        }

        var rows = repository.list("owner");

        assertEquals(
                List.of("ABC123", "DEF456"),
                rows.stream().map(row -> row.get("pnr")).toList()
        );

        assertEquals(
                Map.of(
                        "reservation_id", 1L,
                        "pnr", "ABC123",
                        "status", "PARTIALLY_CANCELLED",
                        "legs", List.of(
                                Map.of(
                                        "flight_id", 102L,
                                        "number", "AO102",
                                        "from", "GMP",
                                        "to", "CJU",
                                        "date", "2026-04-01",
                                        "seats", List.of("3B", "1A")
                                ),
                                Map.of(
                                        "flight_id", 101L,
                                        "number", "AO101",
                                        "from", "CJU",
                                        "to", "GMP",
                                        "date", "2026-04-05",
                                        "seats", List.of()
                                )
                        )
                ),
                rows.getFirst()
        );

        assertTrue(repository.list("nobody").isEmpty());
    }
}
