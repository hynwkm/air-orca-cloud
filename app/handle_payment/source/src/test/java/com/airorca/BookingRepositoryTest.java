package com.airorca;

import java.sql.SQLException;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.Test;

import com.airorca.BookingRepository.Booking;
import com.airorca.BookingRepository.HashMismatchException;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;

class BookingRepositoryTest extends BookingDatabaseFixture {

    private final byte[] firstToken = HexFormat.of().parseHex("ab".repeat(32));
    private final byte[] secondToken = HexFormat.of().parseHex("cd".repeat(32));

    private static ReservationRequest request(String owner, String id, String seat) {
        var passengers = List.of(new Passenger(1, "김", "하늘"));
        var legs = List.of(new Leg(1001, List.of(new Assignment(1, seat))));
        var unsigned = new ReservationRequest(1, id, owner, null, passengers, legs);
        return new ReservationRequest(1, id, owner, RequestHashUtils.generateHashHex(unsigned), passengers, legs);
    }

    @Test
    void storesBinaryHashAndRotatesOnlyPendingToken() throws Exception {
        var request = request("owner", "req-1", "12A");
        var pending = new Booking("req-1", "PENDING", null, null);
        assertEquals(pending, repository.register(request, firstToken));
        assertEquals(pending, repository.find("owner", firstToken));
        assertNull(repository.find("other", firstToken));
        assertEquals(pending, repository.register(request, secondToken));
        assertNull(repository.find("owner", firstToken));
        assertEquals(pending, repository.find("owner", secondToken));
        try (var sql = fixture.createStatement(); var rows = sql.executeQuery("SELECT request_hash FROM booking_request")) {
            assertTrue(rows.next());
            assertArrayEquals(HexFormat.of().parseHex(request.requestHash()), rows.getBytes(1));
            assertFalse(rows.next());
        }
    }

    @Test
    void permitsSameIdForDifferentOwners() throws Exception {
        repository.register(request("owner", "req-1", "12A"), firstToken);
        repository.register(request("other", "req-1", "12B"), secondToken);
        assertNotNull(repository.find("owner", firstToken));
        assertNotNull(repository.find("other", secondToken));
        assertNull(repository.find("owner", secondToken));
    }

    @Test
    void sharedTokenDoesNotBindTwoRequests() throws Exception {
        var pending = repository.register(request("owner", "req-1", "12A"), firstToken);
        assertThrows(SQLException.class, () -> repository.register(request("other", "req-2", "12B"), firstToken));
        assertEquals(pending, repository.find("owner", firstToken));
        assertNull(repository.find("other", firstToken));
    }

    @Test
    void rollsBackWhenReusedIdChangesContents() throws Exception {
        repository.register(request("owner", "req-1", "12A"), firstToken);
        assertThrows(HashMismatchException.class,
                () -> repository.register(request("owner", "req-1", "12B"), secondToken));
        assertEquals(1, rollbacks);
        assertNotNull(repository.find("owner", firstToken));
        assertNull(repository.find("owner", secondToken));
    }

    @Test
    void refusesDifferentIdSpellingEvenWhenDatabaseTreatsIdsAsEqual() throws Exception {
        repository.register(request("owner", "req-1", "12A"), firstToken);
        assertThrows(HashMismatchException.class,
                () -> repository.register(request("owner", "REQ-1", "12A"), secondToken));
        assertNotNull(repository.find("owner", firstToken));
    }

    @Test
    void declineOrCancelDoesNotInsertOrReplaceToken() throws Exception {
        var request = request("owner", "req-1", "12A");
        assertNull(repository.register(request, null));
        try (var sql = fixture.createStatement(); var rows = sql.executeQuery("SELECT COUNT(*) FROM booking_request")) {
            assertTrue(rows.next());
            assertEquals(0, rows.getInt(1));
        }
        var pending = repository.register(request, firstToken);
        assertEquals(pending, repository.register(request, null));
        assertEquals(pending, repository.find("owner", firstToken));
    }

    @Test
    void confirmedRetryReturnsOriginalReservationAndKeepsToken() throws Exception {
        var request = request("owner", "req-1", "12A");
        repository.register(request, firstToken);
        // Worker가 예약 원장과 요청 상태를 확정한 뒤 응답 유실로 재접수하는 경우.
        try (var sql = fixture.createStatement()) {
            sql.execute("INSERT INTO reservation VALUES (7001,'owner','A1B2C3','CONFIRMED','2026-03-01')");
            sql.execute("UPDATE booking_request SET status='CONFIRMED', reservation_id=7001");
        }
        var confirmed = new Booking("req-1", "CONFIRMED", 7001L, "A1B2C3");
        assertEquals(confirmed, repository.register(request, secondToken));
        assertEquals(confirmed, repository.find("owner", firstToken));
        assertNull(repository.find("owner", secondToken));
        assertThrows(HashMismatchException.class,
                () -> repository.register(request("owner", "req-1", "12B"), secondToken));
    }

    @Test
    void refusesToReturnPnrFromAnotherOwnersReservation() throws Exception {
        repository.register(request("owner", "req-1", "12A"), firstToken);
        try (var sql = fixture.createStatement()) {
            sql.execute("INSERT INTO reservation VALUES (7001,'other','A1B2C3','CONFIRMED','2026-03-01')");
            sql.execute("UPDATE booking_request SET status='CONFIRMED', reservation_id=7001");
        }
        assertThrows(SQLException.class, () -> repository.find("owner", firstToken));
    }

    @Test
    void noResubmissionForConflictOrFailure() throws Exception {
        var request = request("owner", "req-1", "12A");
        repository.register(request, firstToken);
        try (var sql = fixture.prepareStatement("UPDATE booking_request SET status=?")) {
            for (String status : List.of("SEAT_CONFLICT", "FAILED")) {
                sql.setString(1, status);
                sql.executeUpdate();
                var expected = new Booking("req-1", status, null, null);
                assertEquals(expected, repository.register(request, secondToken));
                assertEquals(expected, repository.find("owner", firstToken));
                assertNull(repository.find("owner", secondToken));
            }
        }
    }

    @Test
    void listsOnlyOwnersReservationsInTravelOrderAndOmitsCancelledSeatNumbers() throws SQLException {
        try (var sql = fixture.createStatement()) {
            sql.execute("""
                    INSERT INTO reservation VALUES
                        (1,'owner','ABC123','PARTIALLY_CANCELLED','2026-03-02'),
                        (2,'owner','DEF456','CONFIRMED','2026-03-01'),
                        (3,'other','GHI789','CONFIRMED','2026-03-03')
                    """);
            sql.execute("""
                    INSERT INTO flight VALUES
                        (101,'AO101','CJU','GMP','2026-04-05','2026-04-04 23:00:00'),
                        (102,'AO102','GMP','CJU','2026-04-01','2026-04-01 02:00:00')
                    """);
            sql.execute("""
                    INSERT INTO reservation_item VALUES
                        (1,101,1,NULL),(1,101,2,NULL),(1,102,2,'1A'),(1,102,1,'3B'),
                        (2,101,1,'4C'),(3,101,1,'5C')
                    """);
        }
        var rows = repository.list("owner");
        assertEquals(List.of("ABC123", "DEF456"), rows.stream().map(r -> r.get("pnr")).toList());
        assertEquals(Map.of("reservation_id", 1L, "pnr", "ABC123", "status", "PARTIALLY_CANCELLED", "legs",
                List.of(Map.of("flight_id", 102L, "number", "AO102", "from", "GMP", "to", "CJU", "date", "2026-04-01",
                        "seats", List.of("3B", "1A")),
                        Map.of("flight_id", 101L, "number", "AO101", "from", "CJU", "to", "GMP", "date", "2026-04-05",
                                "seats", List.of()))),
                rows.getFirst());
        assertTrue(repository.list("nobody").isEmpty());
    }
}
