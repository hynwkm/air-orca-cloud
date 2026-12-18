/* 기존 DB 테이블을 이용하여 예약 요청 잠금, 좌석 검증 및 예약 데이터 저장을 수행하는 Repository */
package com.airorca;

import java.security.MessageDigest;
import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Statement;
import java.sql.Timestamp;
import java.sql.Types;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;

import com.airorca.common.DatabaseConnection;
import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;
import com.airorca.dto.ReservationResult;
import com.airorca.exception.SeatConflictException;
import com.airorca.exception.SeatConflictException.Reason;

/**
 * ============================================================ Air Orca -
 * Reservation Repository
 * ============================================================
 *
 * 역할: - booking_request 잠금 및 기존 요청 검증 - 항공편 및 좌석 잠금, 실제 예약 가능 여부와 운임 확인 - 예약
 * 원장, 상세, 업무 로그 저장 및 요청 결과 갱신
 *
 * 구현 정책: - Common Layer의 JDBC 연결 및 JSON, 해시 기능 재사용 - 모든 SQL은 Service가 전달한 동일
 * Connection에서 실행 - 트랜잭션 시작, Commit, Rollback 및 Connection 종료는 Service 담당 - 기존
 * DB 테이블, 컬럼, 인덱스 및 ENUM 변경 없음
 */
public final class ReservationRepository {

    // ========================================================
    // 1. DB 연결 및 내부 데이터 구조
    // ========================================================
    // 최초 INSERT를 포함한 PNR 생성 최대 시도 횟수
    private static final int MAX_PNR_ATTEMPTS = 5;

    // 테스트에서는 별도 MySQL 연결을 주입할 수 있다.
    @FunctionalInterface
    interface ConnectionProvider {

        Connection open() throws SQLException;
    }

    private final ConnectionProvider connections;

    public ReservationRepository() {
        this(DatabaseConnection::getConnection);
    }

    ReservationRepository(ConnectionProvider connections) {
        this.connections = Objects.requireNonNull(connections);
    }

    Connection openConnection() throws SQLException {
        return connections.open();
    }

    // 검증을 마친 좌석과 DB에서 조회한 실제 운임을 관리한다.
    // 승객 이름은 기존 Passenger DTO를 그대로 재사용한다.
    record ReservedSeat(long flightId, String seatNo,
            Passenger passenger, long fareKrw) {}

    // ========================================================
    // 2. 예약 요청 조회 및 행 잠금
    // ========================================================
    /**
     * 동일 요청의 중복 처리를 막고 사전 등록된 해시를 검증한다.
     */
    String createOrLockBooking(Connection db, ReservationEvent event)
            throws SQLException {

        ReservationRequest request = Objects.requireNonNull(
                event.reservation(), "reservation"
        );

        if (!event.requestId().equals(request.requestId())
                || !event.cognitoSub().equals(request.cognitoSub())
                || !event.requestHash().equals(request.requestHash())) {

            throw new SQLException("Reservation event identity mismatch.");
        }

        String insertSql = """
        INSERT INTO booking_request
            (cognito_sub, request_id, request_hash, request_data,
             confirmation_token_hash, status)
        VALUES (?, ?, ?, ?, ?, 'PENDING')
        ON DUPLICATE KEY UPDATE request_id = request_id
        """;

        try (var statement = db.prepareStatement(insertSql)) {
            statement.setString(1, event.cognitoSub());
            statement.setString(2, event.requestId());
            statement.setBytes(
                    3,
                    RequestHashUtils.hexToBytes(event.requestHash())
            );
            statement.setString(
                    4,
                    JsonUtils.toJson(request)
            );
            statement.setBytes(
                    5,
                    RequestHashUtils.hexToBytes(event.confirmationTokenHash())
            );

            statement.executeUpdate();
        }
        String selectSql = """
            SELECT cognito_sub, request_id, request_hash,
                   confirmation_token_hash, status
            FROM booking_request
            WHERE cognito_sub = ? AND request_id = ?
            FOR UPDATE
            """;

        try (var statement = db.prepareStatement(selectSql)) {
            statement.setString(1, event.cognitoSub());
            statement.setString(2, event.requestId());

            try (var rows = statement.executeQuery()) {
                if (!rows.next()) {
                    throw new SQLException("Booking request not found.");
                }

                boolean identityMatches
                        = event.cognitoSub().equals(rows.getString("cognito_sub"))
                        && event.requestId().equals(rows.getString("request_id"));

                boolean requestHashMatches = MessageDigest.isEqual(
                        RequestHashUtils.hexToBytes(event.requestHash()),
                        rows.getBytes("request_hash")
                );

                boolean tokenHashMatches = MessageDigest.isEqual(
                        RequestHashUtils.hexToBytes(event.confirmationTokenHash()),
                        rows.getBytes("confirmation_token_hash")
                );

                if (!identityMatches || !requestHashMatches || !tokenHashMatches) {
                    throw new SQLException("Booking request verification failed.");
                }

                return rows.getString("status");
            }
        }
    }

    // ========================================================
    // 3. 항공편 조회 및 잠금
    // ========================================================
    /**
     * 모든 항공편이 운항 예정이며 출발 전인지 검증한다.
     */
    boolean lockFlights(Connection db, ReservationRequest request)
            throws SQLException {

        String sql = """
                SELECT flight_status,
                       departure_at_utc > UTC_TIMESTAMP(6) AS not_departed
                FROM flight
                WHERE flight_id = ?
                FOR SHARE
                """;

        // 공유 잠금으로 운항 상태 변경을 막되 다른 예약의 조회는 허용한다.
        // 원본 구간 순서와 해시를 변경하지 않고 잠금 순서만 정렬한다.
        List<Leg> legs = request.legs().stream()
                .sorted(Comparator.comparingLong(Leg::flightId))
                .toList();

        try (var statement = db.prepareStatement(sql)) {

            for (Leg leg : legs) {

                statement.setLong(1, leg.flightId());

                try (var rows = statement.executeQuery()) {

                    if (!rows.next()
                            || !"SCHEDULED".equals(rows.getString("flight_status"))
                            || !rows.getBoolean("not_departed")) {

                        return false;
                    }
                }
            }
        }

        return true;
    }

    // ========================================================
    // 4. 좌석 잠금 및 운임 조회
    // ========================================================
    /**
     * 모든 구간의 좌석을 일정한 순서로 잠그고 배정 가능 여부를 검증한다.
     */
    List<ReservedSeat> lockSeats(Connection db, ReservationRequest request)
            throws SQLException, SeatConflictException {

        String seatSql = """
                SELECT seat_no, sale_status, fare_krw
                FROM flight_seat
                WHERE flight_id = ? AND seat_no = ?
                FOR UPDATE
                """;

        // 현재 읽기(locking read)를 사용하여 이전 트랜잭션의 확정 예약을 확인한다.
        String bookingSql = """
                SELECT item_id
                FROM reservation_item
                WHERE flight_id = ? AND seat_no = ?
                  AND leg_status = 'CONFIRMED'
                FOR UPDATE
                """;

        String deleteExpiredHoldSql = """
        DELETE FROM seat_hold
        WHERE flight_id = ?
          AND seat_no = ?
          AND expires_at <= UTC_TIMESTAMP(6)
        """;

        String activeHoldSql = """
        SELECT cognito_sub, request_id
        FROM seat_hold
        WHERE flight_id = ?
          AND seat_no = ?
        FOR UPDATE
        """;

        Map<Integer, Passenger> passengers = new HashMap<>();

        for (Passenger passenger : request.passengers()) {

            passengers.put(passenger.passengerRef(), passenger);
        }

        List<ReservedSeat> seats = new ArrayList<>();

        List<Leg> legs = request.legs().stream()
                .sorted(Comparator.comparingLong(Leg::flightId))
                .toList();
        try (var seat = db.prepareStatement(seatSql); var booking = db.prepareStatement(bookingSql); var deleteHold = db.prepareStatement(deleteExpiredHoldSql); var activeHold = db.prepareStatement(activeHoldSql)) {

            for (Leg leg : legs) {

                // flight_id, seat_no 순서를 유지하여 교차 잠금 가능성을 줄인다.
                List<Assignment> assignments = leg.assignments().stream()
                        .sorted(Comparator.comparing(Assignment::seatNo))
                        .toList();

                for (Assignment assignment : assignments) {

                    seat.setLong(1, leg.flightId());
                    seat.setString(2, assignment.seatNo());

                    String seatNo;
                    long fare;

                    try (var rows = seat.executeQuery()) {

                        if (!rows.next()) {
                            throw new SeatConflictException(
                                    Reason.SEAT_NOT_FOUND
                            );
                        }

                        seatNo = rows.getString("seat_no");

                        if (!assignment.seatNo().equals(seatNo)) {
                            throw new SeatConflictException(
                                    Reason.SEAT_NOT_FOUND
                            );
                        }

                        if (!"OPEN".equals(rows.getString("sale_status"))) {
                            throw new SeatConflictException(
                                    Reason.SEAT_BLOCKED
                            );
                        }

                        fare = rows.getLong("fare_krw");
                    }

                    // 만료된 임시 좌석 점유를 제거한다.
                    deleteHold.setLong(1, leg.flightId());
                    deleteHold.setString(2, seatNo);
                    deleteHold.executeUpdate();

                    // 아직 유효한 임시 좌석 점유가 있는지 확인한다.
                    activeHold.setLong(1, leg.flightId());
                    activeHold.setString(2, seatNo);

                    try (var rows = activeHold.executeQuery()) {
                        if (rows.next()) {
                            throw new SeatConflictException(
                                    Reason.SEAT_ALREADY_BOOKED
                            );
                        }
                    }

                    booking.setLong(1, leg.flightId());
                    booking.setString(2, seatNo);

                    try (var rows = booking.executeQuery()) {
                        if (rows.next()) {
                            throw new SeatConflictException(
                                    Reason.SEAT_ALREADY_BOOKED
                            );
                        }
                    }

                    seats.add(new ReservedSeat(
                            leg.flightId(),
                            seatNo,
                            passengers.get(assignment.passengerRef()),
                            fare
                    ));
                }
            }
        }
        // 좌석 잠금은 ResultSet을 닫아도 트랜잭션 종료 전까지 유지된다.
        // flight_seat.sale_status는 변경하지 않는다.
        return List.copyOf(seats);
    }

    void insertSeatHolds(
            Connection db,
            ReservationRequest request,
            List<ReservedSeat> seats)
            throws SQLException {

        Timestamp expiresAt;

        String expirySql = """
            SELECT DATE_ADD(UTC_TIMESTAMP(6), INTERVAL 5 MINUTE)
            """;

        try (var statement = db.prepareStatement(expirySql); var rows = statement.executeQuery()) {

            if (!rows.next()) {
                throw new SQLException("Could not calculate hold expiration.");
            }

            expiresAt = rows.getTimestamp(1);
        }

        String sql = """
            INSERT INTO seat_hold
                (flight_id, seat_no, cognito_sub, request_id, expires_at)
            VALUES (?, ?, ?, ?, ?)
            """;

        try (var statement = db.prepareStatement(sql)) {
            for (ReservedSeat seat : seats) {
                statement.setLong(1, seat.flightId());
                statement.setString(2, seat.seatNo());
                statement.setString(3, request.cognitoSub());
                statement.setString(4, request.requestId());
                statement.setTimestamp(5, expiresAt);

                requireOneRow(statement.executeUpdate());
            }
        }
    }

    /**
     * 결제 완료 이벤트 처리 전 모든 임시 좌석 점유가 유효한지 검증한다.
     */
    boolean verifySeatHolds(
            Connection db,
            ReservationRequest request)
            throws SQLException {

        String sql = """
            SELECT cognito_sub, request_id,
                   expires_at > UTC_TIMESTAMP(6) AS not_expired
            FROM seat_hold
            WHERE flight_id = ? AND seat_no = ?
            FOR UPDATE
            """;

        List<Leg> legs = request.legs().stream()
                .sorted(Comparator.comparingLong(Leg::flightId))
                .toList();

        try (var statement = db.prepareStatement(sql)) {

            for (Leg leg : legs) {

                List<Assignment> assignments = leg.assignments().stream()
                        .sorted(Comparator.comparing(Assignment::seatNo))
                        .toList();

                for (Assignment assignment : assignments) {

                    statement.setLong(1, leg.flightId());
                    statement.setString(2, assignment.seatNo());

                    try (var rows = statement.executeQuery()) {

                        if (!rows.next()) {
                            return false;
                        }

                        boolean ownerMatches
                                = request.cognitoSub().equals(
                                        rows.getString("cognito_sub")
                                )
                                && request.requestId().equals(
                                        rows.getString("request_id")
                                );

                        boolean notExpired = rows.getBoolean("not_expired");

                        if (!ownerMatches || !notExpired) {
                            return false;
                        }
                    }
                }
            }
        }

        return true;
    }

    List<ReservedSeat> getHeldSeats(
            Connection db,
            ReservationRequest request)
            throws SQLException {

        Map<Integer, Passenger> passengers = new HashMap<>();

        for (Passenger passenger : request.passengers()) {
            passengers.put(passenger.passengerRef(), passenger);
        }

        String sql = """
            SELECT fs.fare_krw
            FROM flight_seat fs
            JOIN seat_hold sh
              ON sh.flight_id = fs.flight_id
             AND sh.seat_no = fs.seat_no
            WHERE fs.flight_id = ?
              AND fs.seat_no = ?
              AND sh.cognito_sub = ?
              AND sh.request_id = ?
              AND sh.expires_at > UTC_TIMESTAMP(6)
            FOR UPDATE
            """;

        List<ReservedSeat> seats = new ArrayList<>();

        List<Leg> legs = request.legs().stream()
                .sorted(Comparator.comparingLong(Leg::flightId))
                .toList();

        try (var statement = db.prepareStatement(sql)) {
            for (Leg leg : legs) {
                for (Assignment assignment : leg.assignments()) {
                    statement.setLong(1, leg.flightId());
                    statement.setString(2, assignment.seatNo());
                    statement.setString(3, request.cognitoSub());
                    statement.setString(4, request.requestId());

                    try (var rows = statement.executeQuery()) {
                        if (!rows.next()) {
                            throw new SQLException("Seat hold is no longer valid.");
                        }

                        seats.add(new ReservedSeat(
                                leg.flightId(),
                                assignment.seatNo(),
                                passengers.get(assignment.passengerRef()),
                                rows.getLong("fare_krw")
                        ));
                    }
                }
            }
        }

        return List.copyOf(seats);
    }

    /**
     * 예약 확정 후 해당 요청의 임시 좌석 점유를 해제한다.
     */
    void deleteSeatHolds(
            Connection db,
            ReservationRequest request)
            throws SQLException {

        String sql = """
            DELETE FROM seat_hold
            WHERE cognito_sub = ?
              AND request_id = ?
            """;

        try (var statement = db.prepareStatement(sql)) {
            statement.setString(1, request.cognitoSub());
            statement.setString(2, request.requestId());

            statement.executeUpdate();
        }
    }

    void updateBookingStatus(
            Connection db,
            ReservationRequest request,
            String status)
            throws SQLException {

        String sql = """
        UPDATE booking_request
        SET status = ?, result_data = ?
        WHERE cognito_sub = ? AND request_id = ?
          AND request_hash = ? AND status = 'PENDING'
        """;

        String resultData = JsonUtils.toJson(Map.of(
                "request_id", request.requestId(),
                "status", status
        ));

        try (var statement = db.prepareStatement(sql)) {
            statement.setString(1, status);
            statement.setString(2, resultData);
            statement.setString(3, request.cognitoSub());
            statement.setString(4, request.requestId());
            statement.setBytes(
                    5,
                    RequestHashUtils.hexToBytes(request.requestHash())
            );

            requireOneRow(statement.executeUpdate());
        }
    }

    void expireBooking(
            Connection db,
            ReservationRequest request)
            throws SQLException {

        String sql = """
        UPDATE booking_request
        SET status = 'EXPIRED',
            result_data = ?,
            updated_at = UTC_TIMESTAMP(6)
        WHERE cognito_sub = ? AND request_id = ?
          AND request_hash = ? AND status = 'PAYMENT_PENDING'
        """;

        String resultData = JsonUtils.toJson(Map.of(
                "request_id", request.requestId(),
                "status", "EXPIRED"
        ));

        try (var statement = db.prepareStatement(sql)) {
            statement.setString(1, resultData);
            statement.setString(2, request.cognitoSub());
            statement.setString(3, request.requestId());
            statement.setBytes(
                    4,
                    RequestHashUtils.hexToBytes(request.requestHash())
            );

            requireOneRow(statement.executeUpdate());
        }
    }

    // ========================================================
    // 5. 예약 원장 생성 및 PNR 중복 처리
    // ========================================================
    ReservationResult insertReservation(
            Connection db, ReservationRequest request)
            throws SQLException {

        String sql = """
                INSERT INTO reservation (pnr, cognito_sub, status, version)
                VALUES (?, ?, 'CONFIRMED', 1)
                """;

        try (var statement = db.prepareStatement(
                sql, Statement.RETURN_GENERATED_KEYS)) {

            for (int attempt = 0; attempt < MAX_PNR_ATTEMPTS; attempt++) {

                String pnr = PnrGenerator.generate();

                statement.setString(1, pnr);
                statement.setString(2, request.cognitoSub());

                try {

                    requireOneRow(statement.executeUpdate());

                } catch (SQLException failure) {

                    // PNR UNIQUE 충돌만 새 번호로 재시도한다.
                    // Deadlock, 연결 실패 및 다른 제약조건 오류는 상위로 전달한다.
                    if (isDuplicateKey(failure, "uk_reservation_pnr")
                            && attempt + 1 < MAX_PNR_ATTEMPTS) {

                        continue;
                    }

                    throw failure;
                }

                try (var keys = statement.getGeneratedKeys()) {

                    if (!keys.next()) {

                        throw new SQLException(
                                "Reservation ID was not generated."
                        );
                    }

                    long id = keys.getLong(1);

                    return ReservationResult.confirmed(
                            request.requestId(),
                            id,
                            pnr
                    );
                }
            }
        }

        throw new SQLException("PNR generation attempts exhausted.");
    }

    // ========================================================
    // 6. 승객별 및 구간별 예약 상세 저장
    // ========================================================
    void insertItems(
            Connection db,
            long reservationId,
            List<ReservedSeat> seats)
            throws SQLException, SeatConflictException {

        String sql = """
                INSERT INTO reservation_item
                    (reservation_id, passenger_ref, family_name, given_name,
                     flight_id, seat_no, leg_status, booked_fare_krw)
                VALUES (?, ?, ?, ?, ?, ?, 'CONFIRMED', ?)
                """;

        try (var statement = db.prepareStatement(sql)) {

            for (ReservedSeat seat : seats) {

                statement.setLong(1, reservationId);
                statement.setInt(2, seat.passenger().passengerRef());
                statement.setString(3, seat.passenger().familyName());
                statement.setString(4, seat.passenger().givenName());
                statement.setLong(5, seat.flightId());
                statement.setString(6, seat.seatNo());
                statement.setLong(7, seat.fareKrw());

                try {

                    requireOneRow(statement.executeUpdate());

                } catch (SQLException failure) {

                    // 잠금 절차를 따르지 않는 다른 쓰기 경로가 있어도
                    // 기존 UNIQUE 제약조건으로 이중 좌석 배정을 막는다.
                    if (isDuplicateKey(failure, "uk_flight_seat_assignment")) {

                        throw new SeatConflictException(
                                Reason.SEAT_ALREADY_BOOKED
                        );
                    }

                    throw failure;
                }
            }
        }

        // 일부 상세 INSERT 후 실패하면 Service가 전체 예약 변경을 롤백한다.
    }

    // ========================================================
    // 7. 예약 업무 이력 저장
    // ========================================================
    void insertOperationLog(
            Connection db,
            ReservationRequest request,
            ReservationResult result,
            List<ReservedSeat> seats)
            throws SQLException {

        String sql = """
                INSERT INTO operation_log
                    (actor_type, actor_ref, operation, request_key, request_hash,
                     reservation_id, flight_id, before_data, after_data, result_data)
                VALUES ('CUSTOMER', ?, 'CREATE_RESERVATION', ?, ?, ?, ?, NULL, ?, ?)
                """;

        // 왕복 예약의 대표 flight_id는 정렬된 잠금 순서가 아닌 원본 첫 구간이다.
        // 전체 좌석 배정 및 확정 운임은 JSON에 기록하되
        // 승객 성명은 중복 저장하지 않는다.
        var assignments = seats.stream().map(seat -> Map.of(
                "flight_id", seat.flightId(),
                "passenger_ref", seat.passenger().passengerRef(),
                "seat_no", seat.seatNo(),
                "booked_fare_krw", seat.fareKrw()
        )).toList();

        String afterData = JsonUtils.toJson(Map.of(
                "reservation_id", result.reservationId(),
                "pnr", result.pnr(),
                "status", result.status().name(),
                "version", 1,
                "assignments", assignments
        ));

        try (var statement = db.prepareStatement(sql)) {

            statement.setString(1, request.cognitoSub());
            statement.setString(2, request.requestId());

            statement.setBytes(
                    3,
                    RequestHashUtils.hexToBytes(request.requestHash())
            );

            statement.setLong(4, result.reservationId());
            statement.setLong(5, request.legs().get(0).flightId());
            statement.setString(6, afterData);

            statement.setString(
                    7,
                    JsonUtils.toJson(result.toResultData())
            );

            requireOneRow(statement.executeUpdate());
        }
    }

    // ========================================================
    // 8. 예약 요청 최종 상태 갱신
    // ========================================================
    void updateBooking(
            Connection db,
            ReservationRequest request,
            ReservationResult result)
            throws SQLException {

        String sql = """
                UPDATE booking_request
                SET status = ?, reservation_id = ?, result_data = ?
                WHERE cognito_sub = ? AND request_id = ?
                  AND request_hash = ? AND status = 'PAYMENT_PENDING'
                """;

        if (!request.requestId().equals(result.requestId())) {

            throw new SQLException(
                    "Booking result request ID mismatch."
            );
        }

        try (var statement = db.prepareStatement(sql)) {

            statement.setString(1, result.status().name());

            // 실패 결과에는 예약 ID가 없으므로 SQL NULL을 저장한다.
            if (result.reservationId() == null) {

                statement.setNull(2, Types.BIGINT);

            } else {

                statement.setLong(2, result.reservationId());
            }

            statement.setString(
                    3,
                    JsonUtils.toJson(result.toResultData())
            );

            statement.setString(4, request.cognitoSub());
            statement.setString(5, request.requestId());

            statement.setBytes(
                    6,
                    RequestHashUtils.hexToBytes(request.requestHash())
            );

            // PENDING인 기존 요청 한 건만 갱신해야 한다.
            // confirmation_token_hash, request_hash 등은 변경하지 않는다.
            requireOneRow(statement.executeUpdate());
        }
    }

    // ========================================================
    // 9. SQL 처리 결과 검증
    // ========================================================
    private static void requireOneRow(int affectedRows)
            throws SQLException {

        if (affectedRows != 1) {

            throw new SQLException(
                    "Unexpected affected row count."
            );
        }
    }

    /**
     * MySQL 중복 키 오류(1062) 중 지정된 UNIQUE 인덱스만 식별한다.
     */
    private static boolean isDuplicateKey(
            SQLException failure, String key) {

        if (failure.getErrorCode() != 1062) {

            return false;
        }

        // MySQL 오류는 인덱스명 또는 테이블명.인덱스명을 표시할 수 있다.
        // 식별할 수 없는 오류는 임의로 업무 실패로 변경하지 않고 재시도시킨다.
        String message = failure.getMessage();

        return message != null
                && (message.endsWith("for key '" + key + "'")
                || message.endsWith("." + key + "'"));
    }
}
