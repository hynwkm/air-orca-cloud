/* 항공편별 좌석 상태와 좌석 등급, 운임을 조회하는 Lambda */
package com.airorca;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

import com.airorca.common.ApiResponse;
import com.airorca.common.DatabaseConnection;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

/**
 * ============================================================ Air Orca - Get
 * Seat Availability Handler
 * ============================================================
 *
 * 역할 - 경로에서 항공편 ID를 읽고 flight_seat에서 해당 항공편의 좌석을 조회한다. - reservation_item의 확정
 * 예약과 비교해 각 좌석의 판매 가능 여부를 판단한다.
 *
 * 구현 정책 - 조회 시점의 좌석 상태만 반환한다. 좌석 선택만으로는 예약이 확정되지 않는다.
 */
public class GetSeatAvailabilityHandler
        implements RequestHandler<APIGatewayProxyRequestEvent, APIGatewayProxyResponseEvent> {

    // ========================================================
    // 1. 항공편 ID 형식과 좌석 조회 SQL
    // ========================================================
    private static final Pattern DECIMAL_ID = Pattern.compile("[0-9]+");

    // 판매 차단을 우선하고, 같은 항공편에서 확정된 좌석만 예약 상태로 표시한다.
    // DB 연결은 UTC를 사용한다. 정리 작업 전에도 만료된 점유는 제외한다.
    // 좌석 번호의 숫자 부분부터 정렬해 2A가 10A보다 먼저 나오도록 한다.
    private static final String SEAT_QUERY = """
            SELECT fs.seat_no, fs.cabin_class, fs.fare_krw,
                   CASE
                       WHEN fs.sale_status = 'BLOCKED' THEN 'BLOCKED'
                       WHEN EXISTS (
                           SELECT 1
                           FROM reservation_item ri
                           WHERE ri.flight_id = fs.flight_id
                             AND ri.seat_no = fs.seat_no
                             AND ri.leg_status = 'CONFIRMED'
                       ) THEN 'BOOKED'
                       WHEN EXISTS (
                           SELECT 1 FROM seat_hold h
                           WHERE h.flight_id = fs.flight_id AND h.seat_no = fs.seat_no
                             AND h.expires_at > CURRENT_TIMESTAMP
                       ) THEN 'HELD'
                       ELSE 'AVAILABLE'
                   END AS seat_status
            FROM flight_seat fs
            WHERE fs.flight_id = ?
            ORDER BY CAST(fs.seat_no AS UNSIGNED), fs.seat_no
            """;

    // ========================================================
    // 2. 좌석 응답 형식과 DB 연결 설정
    // ========================================================
    // 화면에서 사용하는 code와 status를 유지하고 나머지 필드는 Layer가 snake_case로 변환한다.
    public record Seat(String code, String status, String cabinClass, long fareKrw) {

    }

    @FunctionalInterface
    interface ConnectionProvider {

        Connection open() throws SQLException;
    }

    private final ConnectionProvider connections;

    public GetSeatAvailabilityHandler() {
        this(DatabaseConnection::getConnection);
    }

    // 테스트에서는 AWS에 연결하지 않고 같은 SQL을 로컬 DB에서 실행한다.
    GetSeatAvailabilityHandler(ConnectionProvider connections) {
        this.connections = connections;
    }

    // ========================================================
    // 3. 항공편 ID 검증과 HTTP 응답 생성
    // ========================================================
    @Override
    public APIGatewayProxyResponseEvent handleRequest(APIGatewayProxyRequestEvent event, Context context) {

        // 공개 GET /flights/{flight_id}/seats 경로에서만 항공편 ID를 읽는다.
        Map<String, String> params = event == null ? null : event.getPathParameters();
        String value = params == null ? null : params.get("flight_id");
        if (value == null || !DECIMAL_ID.matcher(value).matches()) {
            return invalidFlightId();
        }

        // DB는 BIGINT UNSIGNED지만 예약 요청 DTO와 동일하게 양의 long 범위만 허용한다.
        long flightId;
        try {
            flightId = Long.parseLong(value);
        } catch (NumberFormatException overflow) {
            return invalidFlightId();
        }
        if (flightId == 0) {
            return invalidFlightId();
        }

        try {
            // 좌석이 없어도 화면이 동일하게 처리할 수 있도록 빈 배열을 반환한다.
            return ApiResponse.success(200, Map.of("seats", findSeats(flightId)));
        } catch (Exception failure) {
            // 연결 정보나 SQL이 포함될 수 있는 예외 메시지는 기록하지 않는다.
            if (context != null && context.getLogger() != null) {
                context.getLogger().log("Seat query failed: " + failure.getClass().getSimpleName());
            }
            return ApiResponse.error(500, "INTERNAL_SERVER_ERROR", "좌석 정보를 조회하지 못했습니다.");
        }
    }

    private static APIGatewayProxyResponseEvent invalidFlightId() {
        return ApiResponse.error(400, "INVALID_INPUT", "flight_id는 양의 정수여야 합니다.");
    }

    // ========================================================
    // 4. 좌석 조회 결과를 응답 목록으로 변환
    // ========================================================
    private List<Seat> findSeats(long flightId) throws SQLException {
        // RDS Proxy 연결은 조회가 끝나면 응답 직렬화 전에 반환한다.
        try (Connection connection = connections.open(); PreparedStatement statement = connection.prepareStatement(SEAT_QUERY)) {
            statement.setLong(1, flightId);
            List<Seat> seats = new ArrayList<>();
            try (ResultSet rows = statement.executeQuery()) {
                while (rows.next()) {
                    seats.add(new Seat(rows.getString("seat_no"), rows.getString("seat_status"),
                            rows.getString("cabin_class"), rows.getLong("fare_krw")));
                }
            }
            return seats;
        }
    }
}
