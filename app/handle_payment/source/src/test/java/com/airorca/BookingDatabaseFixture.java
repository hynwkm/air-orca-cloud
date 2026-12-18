package com.airorca;

import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.UUID;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;

abstract class BookingDatabaseFixture {

    private final String url = "jdbc:sqlite:file:" + UUID.randomUUID() + "?mode=memory&cache=shared";
    final BookingRepository repository = new BookingRepository(this::openConnection);
    Connection fixture;
    int rollbacks;

    @BeforeEach
    void createSchema() throws SQLException {
        // 테스트마다 독립된 메모리 DB를 유지하고 저장소에는 호출별 새 연결을 제공한다.
        fixture = DriverManager.getConnection(url);
        try (var sql = fixture.createStatement()) {
            sql.execute("""
        CREATE TABLE booking_request (
            cognito_sub TEXT NOT NULL,
            request_id TEXT COLLATE NOCASE NOT NULL,
            request_hash BLOB NOT NULL CHECK(length(request_hash) = 32),
            request_data TEXT NOT NULL,
            confirmation_token_hash BLOB NOT NULL UNIQUE CHECK(length(confirmation_token_hash) = 32),
            status TEXT NOT NULL DEFAULT 'PENDING',
            reservation_id INTEGER UNIQUE,
            PRIMARY KEY(cognito_sub, request_id)
        )
        """);
            sql.execute("""
                    CREATE TABLE seat_hold (
                        cognito_sub TEXT, request_id TEXT, expires_at TEXT)
                    """);
            sql.execute("""
                    INSERT INTO seat_hold VALUES ('owner', 'req-1', datetime('now', '+5 minutes'))
                    """);
            sql.execute("""
                    CREATE TABLE reservation (
                        reservation_id INTEGER PRIMARY KEY, cognito_sub TEXT, pnr TEXT, status TEXT, created_at TEXT)
                    """);
            sql.execute("""
                    CREATE TABLE flight (
                        flight_id INTEGER PRIMARY KEY, flight_no TEXT, origin_code TEXT, destination_code TEXT,
                        departure_local_date TEXT, departure_at_utc TEXT)
                    """);
            sql.execute("""
                    CREATE TABLE reservation_item (
                        reservation_id INTEGER, flight_id INTEGER, passenger_ref INTEGER, seat_no TEXT)
                    """);
        }
    }

    @AfterEach
    void closeDatabase() throws SQLException {
        fixture.close();
    }

    // SQLite가 지원하지 않는 MySQL 문법만 치환한다. 실제 행 잠금 경쟁은 Aurora 통합 테스트 대상이다.
    private Connection openConnection() throws SQLException {
        Connection db = DriverManager.getConnection(url);
        return (Connection) Proxy.newProxyInstance(getClass().getClassLoader(), new Class<?>[]{Connection.class},
                (proxy, method, args) -> {
                    if (method.getName().equals("prepareStatement")) {
                        args[0] = ((String) args[0]).replace("FOR UPDATE", "")
                                .replace("ON DUPLICATE KEY UPDATE request_id = request_id", "ON CONFLICT DO NOTHING");
                    }
                    if (method.getName().equals("rollback")) {
                        rollbacks++;
                    }
                    try {
                        return method.invoke(db, args);
                    } catch (InvocationTargetException wrapper) {
                        throw wrapper.getCause();
                    }
                });
    }
}
