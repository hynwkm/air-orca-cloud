/* 예약 요청을 저장하고 사용자의 예약 결과와 목록을 조회하는 클래스 */
package com.airorca;

import com.airorca.common.DatabaseConnection;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationRequest;

import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/**
 * ============================================================
 * Air Orca - Booking Repository
 * ============================================================
 *
 * 역할
 * - 같은 사용자가 같은 요청 ID로 다시 결제하면 예약 내용의 해시를 비교한다.
 * - 예약이 확정되면 예약 원장에서 예약번호(PNR)를 가져온다.
 *
 * 구현 정책
 * - 요청 등록과 조회 토큰 교체를 한 트랜잭션으로 처리한다.
 */
class BookingRepository {
    // ========================================================
    // 1. 예약 처리 결과와 DB 연결 방식
    // ========================================================

    record Booking(String requestId, String status, Long reservationId, String pnr) {
    }

    static class HashMismatchException extends Exception {
    }

    @FunctionalInterface
    interface ConnectionProvider {
        Connection open() throws SQLException;
    }

    // ========================================================
    // 2. 예약 요청 등록·조회 및 예약 목록 조회 SQL
    // ========================================================

    // 동시 최초 접수는 복합 PK로 직렬화한다. 중복 시 기존 해시와 상태를 덮어쓰지 않는다.
    private static final String REGISTER = """
            INSERT INTO booking_request
                (cognito_sub, request_id, request_hash, confirmation_token_hash, status)
            VALUES (?, ?, ?, ?, 'PENDING')
            ON DUPLICATE KEY UPDATE request_id = request_id
            """;

    // Worker의 내부 result_data를 노출하지 않고 예약 원장에서 본인의 PNR만 가져온다.
    private static final String LOOKUP = """
            SELECT b.cognito_sub, b.request_id, b.request_hash, b.confirmation_token_hash,
                   b.status, b.reservation_id, r.cognito_sub AS reservation_owner, r.pnr
            FROM booking_request b
            LEFT JOIN reservation r ON r.reservation_id = b.reservation_id
                                   AND r.cognito_sub = b.cognito_sub
            WHERE b.cognito_sub = ?
            """;

    private static final String ROTATE_TOKEN = """
            UPDATE booking_request SET confirmation_token_hash = ?
            WHERE cognito_sub = ? AND request_id = ? AND status = 'PENDING'
            """;

    // 예약, 항공편, 승객 순으로 정렬해야 아래 list 메서드가 같은 예약의 좌석을 연속해서 읽을 수 있다.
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

    // ========================================================
    // 3. Common Layer를 통한 DB 연결
    // ========================================================

    private final ConnectionProvider connections;

    BookingRepository() {
        this(DatabaseConnection::getConnection);
    }

    BookingRepository(ConnectionProvider connections) {
        this.connections = connections;
    }

    // ========================================================
    // 4. 예약 요청 등록과 중복 확인
    // ========================================================

    Booking register(ReservationRequest request, byte[] tokenHash) throws SQLException, HashMismatchException {
        byte[] requestHash = RequestHashUtils.hexToBytes(request.requestHash());
        try (Connection db = connections.open()) {
            // 결제 거절·취소는 이미 승인된 동일 요청이 있는지만 확인한다.
            if (tokenHash == null) {
                return checkRequest(db, request, requestHash, null);
            }

            db.setAutoCommit(false);
            try {
                try (var insert = db.prepareStatement(REGISTER)) {
                    insert.setString(1, request.cognitoSub());
                    insert.setString(2, request.requestId());
                    insert.setBytes(3, requestHash);
                    insert.setBytes(4, tokenHash);
                    insert.executeUpdate();
                }
                Booking booking = checkRequest(db, request, requestHash, tokenHash);
                // 내부 Lambda 호출 전에 커밋하고 RDS Proxy 연결을 반환한다.
                db.commit();
                return booking;
            } catch (SQLException | HashMismatchException | RuntimeException failure) {
                try {
                    db.rollback();
                } catch (SQLException rollbackFailure) {
                    failure.addSuppressed(rollbackFailure);
                }
                throw failure;
            }
        }
    }

    // 승인 요청은 토큰을 교체하는 동안 같은 행이 변경되지 않도록 FOR UPDATE로 잠근다.
    private Booking checkRequest(Connection db, ReservationRequest request, byte[] requestHash, byte[] tokenHash)
            throws SQLException, HashMismatchException {
        String sql = LOOKUP + " AND b.request_id = ?" + (tokenHash == null ? "" : " FOR UPDATE");
        Booking booking;
        try (var select = db.prepareStatement(sql)) {
            select.setString(1, request.cognitoSub());
            select.setString(2, request.requestId());
            try (var rows = select.executeQuery()) {
                if (!rows.next()) {
                    if (tokenHash == null) {
                        return null;
                    }
                    // PK가 아닌 토큰 UNIQUE 제약으로 INSERT가 생략된 경우다.
                    throw new SQLException("Booking request not found after insert");
                }
                // DB 정렬 규칙이 대소문자를 구분하지 않으므로 원문도 일치해야 한다.
                if (!request.cognitoSub().equals(rows.getString("cognito_sub"))
                        || !request.requestId().equals(rows.getString("request_id"))
                        || !MessageDigest.isEqual(requestHash, rows.getBytes("request_hash"))) {
                    throw new HashMismatchException();
                }
                booking = readBooking(rows);
                if (tokenHash == null || !"PENDING".equals(booking.status())
                        || MessageDigest.isEqual(tokenHash, rows.getBytes("confirmation_token_hash"))) {
                    return booking;
                }
            }
        }

        // 같은 해시의 대기 중 재요청만 새 토큰으로 교체한다.
        try (var update = db.prepareStatement(ROTATE_TOKEN)) {
            update.setBytes(1, tokenHash);
            update.setString(2, request.cognitoSub());
            update.setString(3, request.requestId());
            if (update.executeUpdate() != 1) {
                throw new SQLException("Pending booking token was not updated");
            }
        }
        return booking;
    }

    // ========================================================
    // 5. 조회 토큰으로 예약 처리 결과 확인
    // ========================================================

    Booking find(String sub, byte[] tokenHash) throws SQLException {
        try (Connection db = connections.open();
                var select = db.prepareStatement(LOOKUP + " AND b.confirmation_token_hash = ?")) {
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

    // 확정된 예약만 소유자와 6자리 예약번호를 확인한 뒤 응답에 포함한다.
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

    // ========================================================
    // 6. 예약별로 항공편과 좌석을 묶어 목록 생성
    // ========================================================

    List<Map<String, Object>> list(String sub) throws SQLException {
        try (Connection db = connections.open(); var select = db.prepareStatement(RESERVATIONS)) {
            select.setString(1, sub);
            try (var rows = select.executeQuery()) {
                // 정렬된 결과를 한 번만 순회하며 예약별 구간과 승객별 좌석을 묶는다.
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
                        reservations.add(Map.of("reservation_id", reservationId, "pnr", rows.getString("pnr"), "status",
                                rows.getString("status"), "legs", legs));
                    }
                    long flightId = rows.getLong("flight_id");
                    if (rows.wasNull()) {
                        continue;
                    }
                    if (seats == null || flightId != previousFlight) {
                        previousFlight = flightId;
                        seats = new ArrayList<>();
                        legs.add(Map.of("flight_id", flightId, "number", rows.getString("flight_no"), "from",
                                rows.getString("origin_code"), "to", rows.getString("destination_code"), "date",
                                rows.getString("departure_local_date"), "seats", seats));
                    }
                    // 취소된 구간도 표시하되 반환된 좌석(NULL)은 목록에서 제외한다.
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
