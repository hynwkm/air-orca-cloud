/* 항공편 검색 요청 검증, SQL 좌석 집계 및 Common Layer HTTP 응답을 함께 검증하는 테스트 클래스 */
package com.airorca;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.sql.Statement;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.junit.jupiter.api.Assertions.fail;
import org.junit.jupiter.api.Test;

import com.airorca.common.JsonUtils;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

class SearchFlightsHandlerTest {

    // 실제 실행 날짜와 관계없이 동일한 결과가 나오도록
    // 테스트에서 사용하는 UTC 기준 시각을 고정한다.
    private static final Clock CLOCK = Clock.fixed(
            Instant.parse("2026-12-20T00:00:00Z"),
            ZoneOffset.UTC
    );

    // ========================================================
    // 1. 테스트 요청 및 응답 검증 공통 기능
    // ========================================================
    /**
     * API Gateway의 항공편 검색 요청을 생성한다.
     */
    private static APIGatewayProxyRequestEvent request(
            String from,
            String to,
            String date) {

        return new APIGatewayProxyRequestEvent()
                .withHttpMethod("GET")
                .withQueryStringParameters(Map.of(
                        "origin_code", from,
                        "destination_code", to,
                        "departure_date", date
                ));
    }

    /**
     * Common Layer의 공통 오류 응답 구조를 검증한다.
     */
    private static void assertError(
            APIGatewayProxyResponseEvent response,
            int status,
            String code) {

        // HTTP 상태 코드 검증
        assertEquals(
                status,
                response.getStatusCode()
        );

        // Common Layer를 사용하여 JSON 응답 변환
        var body = JsonUtils.fromJson(
                response.getBody(),
                Map.class
        );

        // 공통 error 객체 검증
        var error = assertInstanceOf(
                Map.class,
                body.get("error")
        );

        // 오류 코드 및 메시지 검증
        assertEquals(code, error.get("code"));

        assertFalse(
                assertInstanceOf(
                        String.class,
                        error.get("message")
                ).isBlank()
        );
    }

    // ========================================================
    // 2. 잘못된 검색 요청 검증
    // ========================================================
    /**
     * 잘못된 입력은 DB에 연결하지 않고 HTTP 400 응답을 반환해야 한다.
     */
    @Test
    void rejectsInvalidRequestsWithoutDatabaseAccess() {

        // DB 연결이 실행되면 즉시 테스트 실패
        var handler = new SearchFlightsHandler(
                new FlightRepository(
                        () -> fail("잘못된 요청에서 DB 연결 시도"),
                        CLOCK
                )
        );

        // 요청 객체 누락
        assertError(
                handler.handleRequest(null, null),
                400,
                "INVALID_INPUT"
        );

        // Query String 누락
        assertError(
                handler.handleRequest(
                        new APIGatewayProxyRequestEvent(),
                        null
                ),
                400,
                "INVALID_INPUT"
        );

        // 필수 파라미터 누락
        var missing = new APIGatewayProxyRequestEvent()
                .withQueryStringParameters(
                        Map.of("origin_code", "GMP")
                );

        assertError(
                handler.handleRequest(missing, null),
                400,
                "INVALID_INPUT"
        );

        // 동일 공항, 잘못된 공항 코드, NUL 문자,
        // 존재하지 않는 날짜 및 잘못된 날짜 형식 검증
        for (var event : List.of(
                request("GMP", "gmp", "2026-12-20"),
                request("GM1", "CJU", "2026-12-20"),
                request("GMP\0", "CJU", "2026-12-20"),
                request("GMP", "CJU", "2026-02-30"),
                request("GMP", "CJU", "2026/12/20")
        )) {

            assertError(
                    handler.handleRequest(event, null),
                    400,
                    "INVALID_INPUT"
            );
        }
    }

    // ========================================================
    // 3. 정상 항공편 검색 및 좌석 집계 검증
    // ========================================================
    /**
     * 정상 항공편 검색 결과와 좌석 상태, 최저 운임 및 JSON 응답 규격을 검증한다.
     */
    @Test
    void returnsFilteredFlightsWithCorrectSeatCountsAndFare()
            throws SQLException {

        // 실제 AWS 대신 SQLite 테스트 DB 사용
        try (Connection db = fixture()) {

            // 운영 Repository에 테스트 DB 연결과
            // 고정 시각만 주입한다.
            var handler = new SearchFlightsHandler(
                    new FlightRepository(
                            () -> db,
                            CLOCK
                    )
            );

            // 공항 코드의 소문자 및 공백 정규화도 함께 검증
            var response = handler.handleRequest(
                    request(" gmp ", "cju", "2026-12-20"),
                    null
            );

            // HTTP 정상 응답 검증
            assertEquals(
                    200,
                    response.getStatusCode()
            );

            // Common Layer의 JSON 응답 헤더 검증
            assertEquals(
                    "application/json; charset=UTF-8",
                    response.getHeaders().get("Content-Type")
            );

            // 일반 JSON 응답은 Base64 인코딩을 사용하지 않는다.
            assertEquals(
                    Boolean.FALSE,
                    response.getIsBase64Encoded()
            );

            // Repository에서 JDBC 연결을 정상적으로 종료했는지 확인
            assertTrue(db.isClosed());

            // 정상 운항편만 출발 시각순으로 반환되어야 한다.
            // 매진 및 좌석 미등록 항공편의 fare는 null이어야 한다.
            // JSON 문자열 순서가 아닌 실제 필드와 값을 비교한다.
            var expected = JsonUtils.fromJson("""
                {
                    "flights": [
                        {
                            "id": 1001,
                            "number": "WA101",
                            "from": "GMP",
                            "to": "CJU",
                            "date": "2026-12-20",
                            "departure": "10:00",
                            "arrival": "11:10",
                            "model": "737-8 7E",
                            "capacity": 5,
                            "available": 1,
                            "fare": 69000,
                            "blocked": 1,
                            "confirmed": 2
                        },
                        {
                            "id": 1002,
                            "number": "WA103",
                            "from": "GMP",
                            "to": "CJU",
                            "date": "2026-12-20",
                            "departure": "11:00",
                            "arrival": "12:10",
                            "model": "737-8 7E",
                            "capacity": 1,
                            "available": 0,
                            "fare": null,
                            "blocked": 0,
                            "confirmed": 1
                        },
                        {
                            "id": 1003,
                            "number": "WA105",
                            "from": "GMP",
                            "to": "CJU",
                            "date": "2026-12-20",
                            "departure": "12:00",
                            "arrival": "13:10",
                            "model": "737-8 7E",
                            "capacity": 0,
                            "available": 0,
                            "fare": null,
                            "blocked": 0,
                            "confirmed": 0
                        }
                    ]
                }
                """, Map.class);

            // 실제 응답 데이터와 예상 결과 비교
            assertEquals(
                    expected,
                    JsonUtils.fromJson(
                            response.getBody(),
                            Map.class
                    )
            );
        }
    }

    // ========================================================
    // 4. 검색 결과가 없는 경우 검증
    // ========================================================
    /**
     * 항공편이 존재하지 않는 경우에도 HTTP 200 및 빈 배열을 반환해야 한다.
     */
    @Test
    void returnsEmptyFlights() {

        var handler = new SearchFlightsHandler(
                new FlightRepository(
                        SearchFlightsHandlerTest::fixture,
                        CLOCK
                )
        );

        // 테스트 데이터가 없는 날짜 검색
        var response = handler.handleRequest(
                request("GMP", "CJU", "2026-12-22"),
                null
        );

        assertEquals(
                200,
                response.getStatusCode()
        );

        // {"flights":[]} 응답 확인
        assertEquals(
                Map.of("flights", List.of()),
                JsonUtils.fromJson(
                        response.getBody(),
                        Map.class
                )
        );
    }

    // ========================================================
    // 5. DB 연결 실패 및 내부 정보 노출 방지 검증
    // ========================================================
    /**
     * DB 장애 발생 시 HTTP 500을 반환하고, 내부 SQL 오류 정보는 외부에 노출하지 않아야 한다.
     */
    @Test
    void hidesDatabaseFailureDetails() {

        // DB 연결 실패 상황을 의도적으로 발생시킨다.
        var handler = new SearchFlightsHandler(
                new FlightRepository(
                        () -> {
                            throw new SQLException("private-sql-detail");
                        },
                        CLOCK
                )
        );

        var response = handler.handleRequest(
                request("GMP", "CJU", "2026-12-20"),
                null
        );

        // Common Layer의 공통 오류 응답 확인
        assertError(
                response,
                500,
                "INTERNAL_SERVER_ERROR"
        );

        // 내부 DB 오류 내용이 응답에 포함되지 않는지 확인
        assertFalse(
                response.getBody().contains("private-sql-detail")
        );
    }

    // ========================================================
    // 6. SQLite 테스트 전용 DB 생성
    // ========================================================
    /**
     * 항공편 검색에 필요한 테스트용 테이블과 데이터를 생성한다.
     *
     * 실제 Aurora 또는 온프레미스 MySQL에 접근하지 않는다. 테스트마다 독립적인 메모리 DB를 사용한다.
     *
     * @return 테스트용 DB 연결
     * @throws SQLException 테스트 DB 생성 실패
     */
    private static Connection fixture() throws SQLException {

        // 별도의 물리 DB 파일을 생성하지 않는 메모리 DB
        Connection db = DriverManager.getConnection(
                "jdbc:sqlite::memory:"
        );

        try (Statement sql = db.createStatement()) {

            // =================================================
            // 6-1. 항공편 테이블 생성
            // =================================================
            sql.execute("""
                CREATE TABLE flight (
                    flight_id INTEGER PRIMARY KEY,
                    flight_no TEXT,
                    origin_code TEXT,
                    destination_code TEXT,
                    departure_local_date TEXT,
                    departure_at_utc TEXT,
                    arrival_at_utc TEXT,
                    flight_status TEXT
                )
                """);

            // =================================================
            // 6-2. 항공편 좌석 테이블 생성
            // =================================================
            sql.execute("""
                CREATE TABLE flight_seat (
                    flight_id INTEGER,
                    seat_no TEXT,
                    sale_status TEXT,
                    fare_krw INTEGER,
                    PRIMARY KEY (flight_id, seat_no)
                )
                """);

            // =================================================
            // 6-3. 예약 상세 테이블 생성
            // =================================================
            // 운영 DB와 동일하게 항공편별 좌석 중복 배정을 제한한다.
            sql.execute("""
                CREATE TABLE reservation_item (
                    item_id INTEGER PRIMARY KEY,
                    flight_id INTEGER,
                    seat_no TEXT,
                    leg_status TEXT,
                    UNIQUE (flight_id, seat_no)
                )
                """);

            // =================================================
            // 6-4. 테스트용 항공편 데이터 등록
            // =================================================

            /*
             * 1001: 정상 항공편
             * 1002: 매진 항공편
             * 1003: 좌석 미등록 항공편
             * 1004: 취소 항공편
             * 1005: 출발 시각이 지난 항공편
             * 1006: 다른 방향 항공편
             * 1007: 다른 날짜 항공편
             * 1008: 검색 기준 시각과 출발 시각이 동일
             * 1009: DEPARTED 상태 항공편
             *
             * UTC 시각은 Repository의 검색 기준과 동일하게
             * 소수점 이하 6자리로 저장한다.
             */
            sql.execute("""
                INSERT INTO flight VALUES

                (1002,'WA103','GMP','CJU','2026-12-20',
                 '2026-12-20 02:00:00.000000',
                 '2026-12-20 03:10:00.000000','SCHEDULED'),

                (1001,'WA101','GMP','CJU','2026-12-20',
                 '2026-12-20 01:00:00.000000',
                 '2026-12-20 02:10:00.000000','SCHEDULED'),

                (1003,'WA105','GMP','CJU','2026-12-20',
                 '2026-12-20 03:00:00.000000',
                 '2026-12-20 04:10:00.000000','SCHEDULED'),

                (1004,'WA107','GMP','CJU','2026-12-20',
                 '2026-12-20 04:00:00.000000',
                 '2026-12-20 05:10:00.000000','CANCELLED'),

                (1005,'WA109','GMP','CJU','2026-12-20',
                 '2026-12-19 23:00:00.000000',
                 '2026-12-20 00:10:00.000000','SCHEDULED'),

                (1006,'WA102','CJU','GMP','2026-12-20',
                 '2026-12-20 01:00:00.000000',
                 '2026-12-20 02:10:00.000000','SCHEDULED'),

                (1007,'WA101','GMP','CJU','2026-12-21',
                 '2026-12-21 01:00:00.000000',
                 '2026-12-21 02:10:00.000000','SCHEDULED'),

                (1008,'WA111','GMP','CJU','2026-12-20',
                 '2026-12-20 00:00:00.000000',
                 '2026-12-20 01:10:00.000000','SCHEDULED'),

                (1009,'WA113','GMP','CJU','2026-12-20',
                 '2026-12-20 05:00:00.000000',
                 '2026-12-20 06:10:00.000000','DEPARTED')
                """);

            // =================================================
            // 6-5. 테스트용 좌석 데이터 등록
            // =================================================
            // 차단 및 예약된 좌석의 운임을 낮게 설정하여
            // 최저 판매 가능 운임 계산에서 제외되는지 확인한다.
            sql.execute("""
                INSERT INTO flight_seat VALUES

                (1001,'1A','OPEN',59000),
                (1001,'1B','OPEN',69000),
                (1001,'1C','BLOCKED',10000),
                (1001,'1D','OPEN',20000),
                (1001,'1E','OPEN',30000),

                (1002,'1A','OPEN',59000),

                (1006,'1A','OPEN',49000)
                """);

            // =================================================
            // 6-6. 테스트용 예약 상세 데이터 등록
            // =================================================
            // 취소된 예약은 운영 DB 스키마와 동일하게
            // seat_no를 NULL로 설정하여 좌석 배정을 해제한다.
            //
            // 다른 항공편의 동일한 좌석 번호가
            // 현재 항공편의 좌석 집계에 영향을 주지 않아야 한다.
            sql.execute("""
                INSERT INTO reservation_item VALUES

                (1,1001,'1D','CONFIRMED'),
                (2,1001,'1E','CONFIRMED'),
                (3,1002,'1A','CONFIRMED'),
                (4,1001,NULL,'CANCELLED'),
                (5,1006,'1A','CONFIRMED')
                """);

            sql.execute("CREATE TABLE seat_hold (flight_id INTEGER, seat_no TEXT, expires_at TEXT)");
            sql.execute("""
                INSERT INTO seat_hold VALUES
                    (1001, '1A', datetime('now', '+5 minutes')),
                    (1001, '1B', CURRENT_TIMESTAMP)
                """);
            return db;

        } catch (SQLException | RuntimeException failure) {

            // 테스트 DB 생성 중 오류 발생 시 연결 반환
            try {

                db.close();

            } catch (SQLException closeFailure) {

                failure.addSuppressed(closeFailure);
            }

            throw failure;
        }
    }
}
