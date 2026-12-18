package com.airorca;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.fail;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.params.ParameterizedTest;
import org.junit.jupiter.params.provider.ValueSource;

import com.airorca.common.JsonUtils;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

class GetSeatAvailabilityHandlerTest {

    private static APIGatewayProxyRequestEvent request(String id) {
        return new APIGatewayProxyRequestEvent().withPathParameters(Map.of("flight_id", id));
    }

    private static void assertError(APIGatewayProxyResponseEvent response, int status, String code) {
        assertEquals(status, response.getStatusCode());
        var body = JsonUtils.fromJson(response.getBody(), Map.class);
        var error = assertInstanceOf(Map.class, body.get("error"));
        assertEquals(code, error.get("code"));
        assertFalse(assertInstanceOf(String.class, error.get("message")).isBlank());
    }

    // 경로 검증을 통과하지 못한 요청은 DB 연결을 시도하지 않는다.
    private final GetSeatAvailabilityHandler noDatabase = new GetSeatAvailabilityHandler(
            () -> fail("잘못된 요청에 DB 연결 시도"));

    @Test
    void rejectsMissingPathParameters() {
        assertError(noDatabase.handleRequest(null, null), 400, "INVALID_INPUT");
        assertError(noDatabase.handleRequest(new APIGatewayProxyRequestEvent(), null), 400, "INVALID_INPUT");
        var event = new APIGatewayProxyRequestEvent().withPathParameters(Map.of("id", "1"));
        assertError(noDatabase.handleRequest(event, null), 400, "INVALID_INPUT");
    }

    @ParameterizedTest
    @ValueSource(strings = {"", " ", "0", "-1", "+1", "2.5", "12A", "1 OR 1=1", "9223372036854775808"})
    void rejectsInvalidId(String id) {
        assertError(noDatabase.handleRequest(request(id), null), 400, "INVALID_INPUT");
    }

    @Test
    void returnsOrderedSeatsWithBookingStatusAndUnsignedFare() throws SQLException {
        try (Connection db = fixture()) {
            var handler = new GetSeatAvailabilityHandler(() -> db);
            var response = handler.handleRequest(request("1"), null);
            assertTrue(db.isClosed());
            assertEquals(200, response.getStatusCode());
            assertEquals(Boolean.FALSE, response.getIsBase64Encoded());
            assertEquals("application/json; charset=UTF-8", response.getHeaders().get("Content-Type"));
            var body = JsonUtils.fromJson(response.getBody(), Map.class);
            var expected = JsonUtils.fromJson("""
                    {"seats": [
                        {"code":"2A","status":"AVAILABLE","cabin_class":"ECONOMY","fare_krw":55000},
                        {"code":"2B","status":"BOOKED","cabin_class":"ECONOMY","fare_krw":55000},
                        {"code":"2C","status":"HELD","cabin_class":"ECONOMY","fare_krw":55000},
                        {"code":"10A","status":"BLOCKED","cabin_class":"BUSINESS","fare_krw":4294967295}
                    ]}
                    """, Map.class);
            assertEquals(expected, body);
        }
    }

    @Test
    void acceptsLongMaxValueAndKeepsEmptyArray() {
        var handler = new GetSeatAvailabilityHandler(GetSeatAvailabilityHandlerTest::fixture);
        var response = handler.handleRequest(request(Long.toString(Long.MAX_VALUE)), null);
        assertEquals(200, response.getStatusCode());
        assertEquals(Map.of("seats", List.of()), JsonUtils.fromJson(response.getBody(), Map.class));
    }

    @Test
    void hidesDatabaseFailureDetails() {
        var handler = new GetSeatAvailabilityHandler(() -> {
            throw new SQLException("private-sql-detail");
        });
        var response = handler.handleRequest(request("1001"), null);
        assertError(response, 500, "INTERNAL_SERVER_ERROR");
        assertFalse(response.getBody().contains("private-sql-detail"));
    }

    // 실제 조회에 필요한 열만 구성한다. 다른 항공편의 같은 좌석과 취소된 배정도 포함한다.
    private static Connection fixture() throws SQLException {
        Connection db = DriverManager.getConnection("jdbc:sqlite::memory:");
        try (Statement sql = db.createStatement()) {
            sql.execute(
                    "CREATE TABLE flight_seat (flight_id INTEGER, seat_no TEXT, cabin_class TEXT, sale_status TEXT, fare_krw INTEGER)");
            sql.execute("CREATE TABLE reservation_item (flight_id INTEGER, seat_no TEXT, leg_status TEXT)");
            sql.execute("CREATE TABLE seat_hold (flight_id INTEGER, seat_no TEXT, expires_at TEXT)");
            sql.execute("""
                    INSERT INTO seat_hold VALUES
                        (1, '2A', CURRENT_TIMESTAMP),
                        (1, '2C', datetime('now', '+5 minutes')),
                        (2, '2A', datetime('now', '+5 minutes'))
                    """);
            sql.execute("""
                    INSERT INTO flight_seat VALUES
                        (1, '10A', 'BUSINESS', 'BLOCKED', 4294967295),
                        (1, '2B', 'ECONOMY', 'OPEN', 55000),
                        (1, '2A', 'ECONOMY', 'OPEN', 55000),
                        (1, '2C', 'ECONOMY', 'OPEN', 55000),
                        (2, '2A', 'ECONOMY', 'OPEN', 66000)
                    """);
            sql.execute("""
                    INSERT INTO reservation_item VALUES
                        (1, '2B', 'CONFIRMED'), (1, '10A', 'CONFIRMED'),
                        (1, NULL, 'CANCELLED'), (2, '2A', 'CONFIRMED')
                    """);
        }
        return db;
    }
}
