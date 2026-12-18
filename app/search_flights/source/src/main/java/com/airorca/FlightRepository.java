/* RDS Proxy Reader를 통해 운항편을 조회하고 판매 가능한 좌석 및 최저 운임을 집계하는 클래스 */
package com.airorca;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Clock;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Objects;

import com.airorca.common.DatabaseConnection;
import com.airorca.dto.FlightSearchRequest;
import com.airorca.dto.FlightSearchResponse;

/**
 * ============================================================ Air Orca -
 * Flight Repository
 * ============================================================
 *
 * 역할: - Common Layer를 통한 Aurora MySQL 읽기 전용 연결 - 노선 및 출발일에 해당하는 운항 예정 항공편 조회 -
 * 좌석 판매 상태와 확정 예약 정보를 기준으로 좌석 및 운임 집계 - DB의 UTC 시각을 각 공항 현지 시각으로 변환
 *
 * 구현 정책: - ElastiCache 및 DB 변경 작업은 사용하지 않음 - 좌석 상태는 GetSeatAvailabilityHandler와
 * 동일한 기준 적용 - 검색 결과는 참고용이며 실제 좌석 확정은 예약 처리 Lambda에서 수행
 */
public final class FlightRepository {

    // ========================================================
    // 1. 조회 및 응답 변환 설정
    // ========================================================
    // DB의 DATETIME(6) 형식에 맞춰 UTC 검색 기준 시각을 전달한다.
    // 동일한 SQL을 SQLite 테스트에서도 사용할 수 있도록 바인딩한다.
    private static final DateTimeFormatter DB_TIME_FORMAT
            = DateTimeFormatter.ofPattern(
                    "uuuu-MM-dd HH:mm:ss.SSSSSS",
                    Locale.ROOT
            );

    // 프론트엔드에서 사용하는 출도착 시각 표시 형식
    private static final DateTimeFormatter DISPLAY_TIME_FORMAT
            = DateTimeFormatter.ofPattern(
                    "HH:mm",
                    Locale.ROOT
            );

    // 프로젝트의 지원 공항별 현지 시간대
    private static final Map<String, ZoneId> AIRPORT_ZONES = Map.of(
            "GMP", ZoneId.of("Asia/Seoul"),
            "ICN", ZoneId.of("Asia/Seoul"),
            "CJU", ZoneId.of("Asia/Seoul"),
            "NRT", ZoneId.of("Asia/Tokyo"),
            "KIX", ZoneId.of("Asia/Tokyo")
    );

    // ========================================================
    // 2. 항공편 검색 SQL
    // ========================================================

    /*
     * flight           : 항공편 기본 정보
     * flight_seat      : 좌석 판매 상태 및 현재 운임
     * reservation_item : 확정 예약의 좌석 배정 정보
     * seat_hold        : 유효한 점유는 판매 가능 좌석과 최저 운임에서 제외
     *
     * LEFT JOIN을 사용하여 좌석 미등록 또는 매진 항공편도 반환한다.
     *
     * DB의 UNIQUE(flight_id, seat_no) 제약으로
     * 좌석별 중복 집계를 방지한다.
     *
     * 전체 좌석 수에는 임시 점유 좌석도 포함한다.
     */
    private static final String FLIGHT_QUERY = """
        SELECT
            f.flight_id,
            f.flight_no,
            f.origin_code,
            f.destination_code,
            f.departure_local_date,
            f.departure_at_utc,
            f.arrival_at_utc,

            COUNT(fs.seat_no) AS capacity,

            COUNT(CASE
                WHEN fs.sale_status = 'BLOCKED'
                THEN 1
            END) AS blocked,

            COUNT(CASE
                WHEN fs.sale_status = 'OPEN'
                 AND ri.item_id IS NOT NULL
                THEN 1
            END) AS confirmed,

            COUNT(CASE
                WHEN fs.sale_status = 'OPEN'
                 AND ri.item_id IS NULL
                 AND h.flight_id IS NULL
                THEN 1
            END) AS available,

            MIN(CASE
                WHEN fs.sale_status = 'OPEN'
                 AND ri.item_id IS NULL
                 AND h.flight_id IS NULL
                THEN fs.fare_krw
            END) AS fare

        FROM flight f

        LEFT JOIN flight_seat fs
            ON fs.flight_id = f.flight_id

        LEFT JOIN reservation_item ri
            ON ri.flight_id = fs.flight_id
           AND ri.seat_no = fs.seat_no
           AND ri.leg_status = 'CONFIRMED'

        LEFT JOIN seat_hold h
            ON h.flight_id = fs.flight_id
           AND h.seat_no = fs.seat_no
           AND h.expires_at > CURRENT_TIMESTAMP

        WHERE f.origin_code = ?
          AND f.destination_code = ?
          AND f.departure_local_date = ?
          AND f.flight_status = 'SCHEDULED'
          AND f.departure_at_utc > ?

        GROUP BY
            f.flight_id,
            f.flight_no,
            f.origin_code,
            f.destination_code,
            f.departure_local_date,
            f.departure_at_utc,
            f.arrival_at_utc

        ORDER BY
            f.departure_at_utc ASC,
            f.flight_id ASC
        """;

    // ========================================================
    // 3. DB 연결 및 시간 의존성 관리
    // ========================================================
    /**
     * 테스트에서 실제 AWS 대신 로컬 DB 연결을 전달하기 위한 인터페이스
     */
    @FunctionalInterface
    interface ConnectionProvider {

        Connection open() throws SQLException;
    }

    // DB Connection 생성 기능
    private final ConnectionProvider connections;

    // 항공편 출발 여부를 판단하기 위한 기준 시계
    private final Clock clock;

    /**
     * 운영 환경에서 사용하는 기본 생성자
     *
     * Common Layer의 DatabaseConnection을 사용하며 UTC 시스템 시계를 검색 기준으로 사용한다.
     */
    public FlightRepository() {

        this(
                DatabaseConnection::getConnection,
                Clock.systemUTC()
        );
    }

    /**
     * 테스트용 DB 연결 및 기준 시각을 주입하는 생성자
     *
     * 운영용 Secrets Manager 호출 없이 동일한 검색 로직을 검증할 수 있다.
     *
     * @param connections 테스트용 DB 연결 제공 객체
     * @param clock 테스트용 기준 시계
     */
    FlightRepository(
            ConnectionProvider connections,
            Clock clock) {

        this.connections = Objects.requireNonNull(connections);

        this.clock = Objects.requireNonNull(clock);
    }

    // ========================================================
    // 4. 항공편 조회
    // ========================================================
    /**
     * 검증된 검색 조건으로 운항 예정 항공편을 조회한다.
     *
     * @param request 입력 검증이 완료된 검색 요청 DTO
     * @return 항공편 검색 응답 DTO
     * @throws SQLException DB 연결, 조회 또는 결과 변환 실패
     */
    public FlightSearchResponse findFlights(
            FlightSearchRequest request) throws SQLException {

        // 검색 요청 객체 누락 방지
        Objects.requireNonNull(request, "request");

        // 검색 결과를 저장할 항공편 목록
        List<FlightSearchResponse.Flight> flights
                = new ArrayList<>();

        // 조회 완료 또는 오류 발생 시 JDBC 자원을 자동으로 종료한다.
        try (
                Connection connection = connections.open(); PreparedStatement statement
                = connection.prepareStatement(FLIGHT_QUERY)) {

            // =================================================
            // 1. 검색 조건 바인딩
            // =================================================
            // 입력값을 SQL에 직접 결합하지 않고
            // PreparedStatement를 사용하여 SQL Injection 방지
            // 출발 공항 코드
            statement.setString(
                    1,
                    request.originCode()
            );

            // 도착 공항 코드
            statement.setString(
                    2,
                    request.destinationCode()
            );

            // 출발 공항 현지 기준 출발일
            statement.setString(
                    3,
                    request.departureDate().toString()
            );

            // =================================================
            // 2. 현재 UTC 시각 바인딩
            // =================================================
            // 조회 시점의 UTC 시각을 기준으로
            // 이미 출발한 항공편을 검색 결과에서 제외한다.
            LocalDateTime nowUtc = LocalDateTime.ofInstant(
                    clock.instant(),
                    ZoneOffset.UTC
            );

            statement.setString(
                    4,
                    nowUtc.format(DB_TIME_FORMAT)
            );

            // =================================================
            // 3. SQL 실행 및 검색 결과 변환
            // =================================================
            try (ResultSet rows = statement.executeQuery()) {

                while (rows.next()) {

                    // 조회된 항공편을 응답 DTO로 변환
                    flights.add(
                            mapFlight(rows)
                    );
                }
            }
        }

        // 검색 결과가 없더라도 빈 항공편 목록을 반환한다.
        return new FlightSearchResponse(flights);
    }

    // ========================================================
    // 5. DB 조회 결과 변환
    // ========================================================
    /**
     * 조회된 항공편 한 건을 프론트엔드 응답 형식으로 변환한다.
     *
     * @param row SQL 조회 결과
     * @return 개별 항공편 응답 DTO
     * @throws SQLException DB 조회 결과 처리 실패
     */
    private static FlightSearchResponse.Flight mapFlight(
            ResultSet row) throws SQLException {

        // 항공편 고유 식별자 조회
        long id = row.getLong("flight_id");

        // 기존 좌석 조회 및 예약 DTO와 동일하게
        // 양의 long ID 범위를 사용한다.
        if (id <= 0) {

            throw new SQLException(
                    "Invalid flight ID."
            );
        }

        // 출발지 및 도착지 조회
        String from = row.getString("origin_code");

        String to = row.getString("destination_code");

        // JDBC getLong은 SQL NULL을 0으로 반환하므로
        // wasNull()을 사용하여 실제 NULL과 0을 구분한다.
        long fareValue = row.getLong("fare");

        // 매진 또는 좌석 미등록 항공편의 최저 운임은 null로 유지
        Long fare = row.wasNull() ? null : fareValue;

        // DB 조회 결과를 FlightSearchResponse 내부 record로 변환
        return new FlightSearchResponse.Flight(
                id,
                row.getString("flight_no"),
                from,
                to,
                LocalDate.parse(
                        row.getString("departure_local_date")
                ),
                toLocalTime(
                        row.getString("departure_at_utc"),
                        from
                ),
                toLocalTime(
                        row.getString("arrival_at_utc"),
                        to
                ),
                resolveAircraftModel(from, to),
                row.getInt("capacity"),
                row.getInt("available"),
                fare,
                row.getInt("blocked"),
                row.getInt("confirmed")
        );
    }

    // ========================================================
    // 6. UTC 시각 변환
    // ========================================================
    /**
     * DB에 UTC로 저장된 DATETIME을 공항별 현지 시각(HH:mm)으로 변환한다.
     *
     * @param utcValue DB에 저장된 UTC 시각 문자열
     * @param airportCode 출발 또는 도착 공항 코드
     * @return 공항 현지 기준 시각 문자열
     * @throws SQLException 지원하지 않는 공항 시간대
     */
    private static String toLocalTime(
            String utcValue,
            String airportCode) throws SQLException {

        // 공항 코드에 해당하는 시간대 조회
        ZoneId zone = AIRPORT_ZONES.get(airportCode);

        // 지원 공항이 추가되면 시간대 매핑도 함께 추가해야 한다.
        // 알 수 없는 시간대를 임의로 한국 시간으로 표시하지 않는다.
        if (zone == null) {

            throw new SQLException(
                    "Unsupported airport time zone."
            );
        }

        // DATETIME은 시간대가 없는 값이므로
        // DB 저장 규칙에 따라 UTC로 해석한다.
        //
        // JDBC 문자열 형식을 사용하여
        // MySQL과 SQLite에서 동일하게 처리한다.
        LocalDateTime utc = LocalDateTime.parse(
                utcValue.replace(' ', 'T')
        );

        // UTC 시각을 해당 공항의 현지 시간대로 변환
        return utc.atOffset(ZoneOffset.UTC)
                .atZoneSameInstant(zone)
                .format(DISPLAY_TIME_FORMAT);
    }

    // ========================================================
    // 7. 항공기 기종 매핑
    // ========================================================
    /**
     * 출발지 및 도착지를 기준으로 항공기 기종을 반환한다.
     *
     * 현재 DB에는 항공기 기종 컬럼이 없으므로 기존 프론트엔드 app/main.js의 노선별 설정을 사용한다.
     *
     * 역방향 노선에도 동일한 기종을 적용한다. 전체 좌석 수는 하드코딩하지 않고 DB 집계값을 사용한다.
     *
     * @param from 출발 공항 코드
     * @param to 도착 공항 코드
     * @return 노선에 해당하는 항공기 기종
     */
    private static String resolveAircraftModel(
            String from,
            String to) {

        return switch (from + "-" + to) {

            // 김포 ↔ 제주
            // 인천 ↔ 오사카(간사이)
            case "GMP-CJU", "CJU-GMP", "ICN-KIX", "KIX-ICN" ->
                "737-8 7E";

            // 인천 ↔ 도쿄(나리타)
            case "ICN-NRT", "NRT-ICN" ->
                "737-8 7B";

            // 기종 정보가 정의되지 않은 노선
            default ->
                "UNKNOWN";
        };
    }
}
