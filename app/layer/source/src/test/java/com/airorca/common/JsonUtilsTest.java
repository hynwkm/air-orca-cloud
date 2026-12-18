/* JsonUtils.java의 JSON 변환 기능이 공통 규격에 맞게 동작하는지 검증하는 JUnit 5 테스트 클래스 */
package com.airorca.common;

import java.time.Instant;
import java.time.LocalDate;
import java.time.OffsetDateTime;
import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;
import com.fasterxml.jackson.databind.JsonNode;

/**
 * ============================================================ Air Orca -
 * Common JSON Utility Unit Test
 * ============================================================
 *
 * 테스트 목적: - Java 객체 및 JSON 문자열 간 변환 검증 - 공통 snake_case 명명 규칙 검증 - NULL 필드 및 빈
 * 배열 유지 검증 - 날짜 및 시간 변환 규칙 검증 - 잘못된 JSON 입력에 대한 예외 처리 검증 - 예약 요청 DTO의 JSON 변환
 * 일관성 검증
 *
 * 테스트 환경: - Java 21 - JUnit Jupiter - Jackson
 *
 * 실제 AWS 서비스 또는 데이터베이스에 연결하지 않는다.
 */
class JsonUtilsTest {

    // ========================================================
    // 1. 테스트용 DTO 정의
    // ========================================================
    /**
     * 항공편 검색 응답 테스트용 DTO
     *
     * 실제 Search Flights DTO에 의존하지 않고 Common Layer의 JSON 변환 기능만 검증한다.
     */
    public record FlightTestDto(
            long flightId,
            String flightNo,
            int availableSeats,
            Long minFareKrw
            ) {

    }

    /**
     * 날짜 및 시간 변환 테스트용 DTO
     */
    public record DateTimeTestDto(
            LocalDate departureLocalDate,
            Instant departureAtUtc,
            OffsetDateTime arrivalAt
            ) {

    }

    /**
     * 기본 자료형의 NULL 입력 검증용 DTO
     */
    public record PrimitiveTestDto(
            int passengerCount
            ) {

    }

    // ========================================================
    // 2. JSON 직렬화 테스트
    // ========================================================
    /**
     * Java 객체가 정상적인 JSON 문자열로 변환되는지 검증한다.
     */
    @Test
    @DisplayName("Java 객체를 JSON 문자열로 변환")
    void shouldSerializeObjectToJson() {

        // 테스트용 항공편 객체 생성
        FlightTestDto flight = new FlightTestDto(
                1001L,
                "AO101",
                120,
                75000L
        );

        // Java 객체를 JSON 문자열로 변환
        String json = JsonUtils.toJson(flight);

        // JSON 문자열이 정상적으로 생성되었는지 확인
        assertNotNull(json);
        assertFalse(json.isBlank());

        // JSON 객체 구조 확인
        JsonNode node = JsonUtils.fromJson(
                json,
                JsonNode.class
        );

        assertEquals(1001L, node.get("flight_id").asLong());
        assertEquals("AO101", node.get("flight_no").asText());
        assertEquals(120, node.get("available_seats").asInt());
        assertEquals(75000L, node.get("min_fare_krw").asLong());
    }

    // ========================================================
    // 3. JSON 역직렬화 테스트
    // ========================================================
    /**
     * snake_case JSON 문자열을 Java record로 정상적으로 변환할 수 있는지 검증한다.
     */
    @Test
    @DisplayName("JSON 문자열을 Java 객체로 변환")
    void shouldDeserializeJsonToObject() {

        // 테스트용 JSON 문자열
        String json = """
            {
                "flight_id": 1001,
                "flight_no": "AO101",
                "available_seats": 120,
                "min_fare_krw": 75000
            }
            """;

        // JSON 문자열을 Java DTO로 변환
        FlightTestDto flight = JsonUtils.fromJson(
                json,
                FlightTestDto.class
        );

        // 각 필드가 정상적으로 변환되었는지 확인
        assertEquals(1001L, flight.flightId());
        assertEquals("AO101", flight.flightNo());
        assertEquals(120, flight.availableSeats());
        assertEquals(Long.valueOf(75000L), flight.minFareKrw());
    }

    // ========================================================
    // 4. snake_case 명명 규칙 테스트
    // ========================================================
    /**
     * Java의 camelCase 필드명이 JSON의 snake_case로 정상적으로 변환되는지 검증한다.
     */
    @Test
    @DisplayName("JSON 필드명을 snake_case로 변환")
    void shouldUseSnakeCasePropertyNames() {

        FlightTestDto flight = new FlightTestDto(
                1001L,
                "AO101",
                120,
                75000L
        );

        String json = JsonUtils.toJson(flight);

        JsonNode node = JsonUtils.fromJson(
                json,
                JsonNode.class
        );

        // snake_case 필드가 존재하는지 확인
        assertTrue(node.has("flight_id"));
        assertTrue(node.has("flight_no"));
        assertTrue(node.has("available_seats"));
        assertTrue(node.has("min_fare_krw"));

        // 기존 camelCase 필드가 포함되지 않았는지 확인
        assertFalse(node.has("flightId"));
        assertFalse(node.has("flightNo"));
        assertFalse(node.has("availableSeats"));
        assertFalse(node.has("minFareKrw"));
    }

    // ========================================================
    // 5. NULL 필드 유지 테스트
    // ========================================================
    /**
     * 매진된 항공편의 최소 운임처럼 NULL인 필드도 JSON 응답에서 제거되지 않는지 검증한다.
     */
    @Test
    @DisplayName("NULL 필드를 JSON 응답에 유지")
    void shouldPreserveNullFields() {

        // 매진된 항공편 데이터 생성
        FlightTestDto flight = new FlightTestDto(
                1001L,
                "AO101",
                0,
                null
        );

        String json = JsonUtils.toJson(flight);

        JsonNode node = JsonUtils.fromJson(
                json,
                JsonNode.class
        );

        // 최소 운임 필드가 존재하는지 확인
        assertTrue(node.has("min_fare_krw"));

        // 최소 운임 필드의 값이 NULL인지 확인
        assertTrue(node.get("min_fare_krw").isNull());

        // 잔여 좌석 수가 0인지 확인
        assertEquals(0, node.get("available_seats").asInt());
    }

    // ========================================================
    // 6. 빈 배열 유지 테스트
    // ========================================================
    /**
     * 항공편 검색 결과가 없는 경우에도 빈 배열이 JSON 응답에 유지되는지 검증한다.
     */
    @Test
    @DisplayName("빈 배열을 JSON 응답에 유지")
    void shouldPreserveEmptyArrays() {

        // 검색 결과가 없는 항공편 응답 생성
        Map<String, Object> response = Map.of(
                "flights",
                List.of()
        );

        String json = JsonUtils.toJson(response);

        JsonNode node = JsonUtils.fromJson(
                json,
                JsonNode.class
        );

        // flights 필드가 존재하는지 확인
        assertTrue(node.has("flights"));

        // flights 필드가 배열인지 확인
        assertTrue(node.get("flights").isArray());

        // 빈 배열인지 확인
        assertEquals(0, node.get("flights").size());
    }

    // ========================================================
    // 7. 날짜 및 시간 변환 테스트
    // ========================================================
    /**
     * LocalDate, Instant 및 OffsetDateTime이 ISO 8601 형식으로 변환되는지 검증한다.
     */
    @Test
    @DisplayName("날짜 및 시간을 ISO 8601 UTC 형식으로 변환")
    void shouldSerializeDateTimeAsIso8601() {

        // 날짜 및 시간 테스트 데이터 생성
        DateTimeTestDto dateTime = new DateTimeTestDto(
                // 출발 공항 현지 날짜
                LocalDate.of(2026, 12, 20),
                // UTC 기준 출발 시각
                Instant.parse("2026-12-20T01:00:00Z"),
                // 한국 시간 기준 도착 시각
                OffsetDateTime.parse(
                        "2026-12-20T11:10:00+09:00"
                )
        );

        String json = JsonUtils.toJson(dateTime);

        JsonNode node = JsonUtils.fromJson(
                json,
                JsonNode.class
        );

        // 현지 날짜가 정상적인 ISO 날짜 형식인지 확인
        assertEquals(
                "2026-12-20",
                node.get("departure_local_date").asText()
        );

        // 출발 시각이 UTC 형식인지 확인
        assertEquals(
                "2026-12-20T01:00:00Z",
                node.get("departure_at_utc").asText()
        );

        // 도착 시각이 UTC로 변환되었는지 확인
        assertEquals(
                "2026-12-20T02:10:00Z",
                node.get("arrival_at").asText()
        );
    }

    /**
     * ISO 8601 날짜 및 시간 문자열이 Java 날짜 및 시간 객체로 변환되는지 검증한다.
     */
    @Test
    @DisplayName("ISO 8601 날짜 및 시간 역직렬화")
    void shouldDeserializeIso8601DateTime() {

        String json = """
            {
                "departure_local_date": "2026-12-20",
                "departure_at_utc": "2026-12-20T01:00:00Z",
                "arrival_at": "2026-12-20T11:10:00+09:00"
            }
            """;

        DateTimeTestDto result = JsonUtils.fromJson(
                json,
                DateTimeTestDto.class
        );

        // 현지 날짜 검증
        assertEquals(
                LocalDate.of(2026, 12, 20),
                result.departureLocalDate()
        );

        // UTC 출발 시각 검증
        assertEquals(
                Instant.parse("2026-12-20T01:00:00Z"),
                result.departureAtUtc()
        );

        // 도착 시각이 동일한 실제 시점을 나타내는지 확인
        assertEquals(
                Instant.parse("2026-12-20T02:10:00Z"),
                result.arrivalAt().toInstant()
        );

        // 역직렬화된 도착 시각의 UTC 오프셋 확인
        assertEquals(
                0,
                result.arrivalAt().getOffset().getTotalSeconds()
        );
    }

    // ========================================================
    // 8. 잘못된 JSON 입력 테스트
    // ========================================================
    /**
     * 문법이 잘못된 JSON 문자열이 전달되면 IllegalArgumentException이 발생하는지 검증한다.
     */
    @Test
    @DisplayName("잘못된 JSON 문법 입력 거부")
    void shouldRejectMalformedJson() {

        // 닫는 중괄호가 누락된 잘못된 JSON
        String invalidJson = """
            {
                "flight_id": 1001
            """;

        // JSON 역직렬화 실패 시 예외 발생 확인
        assertThrows(
                IllegalArgumentException.class,
                () -> JsonUtils.fromJson(
                        invalidJson,
                        FlightTestDto.class
                )
        );
    }

    // ========================================================
    // 9. 정의되지 않은 JSON 필드 테스트
    // ========================================================
    /**
     * DTO에 정의되지 않은 필드가 전달되는 경우 JSON 역직렬화를 거부하는지 검증한다.
     */
    @Test
    @DisplayName("정의되지 않은 JSON 필드 입력 거부")
    void shouldRejectUnknownProperties() {

        String json = """
            {
                "flight_id": 1001,
                "flight_no": "AO101",
                "available_seats": 120,
                "min_fare_krw": 75000,
                "unknown_field": "invalid"
            }
            """;

        assertThrows(
                IllegalArgumentException.class,
                () -> JsonUtils.fromJson(
                        json,
                        FlightTestDto.class
                )
        );
    }

    // ========================================================
    // 10. 기본 자료형 NULL 입력 테스트
    // ========================================================
    /**
     * int 또는 long과 같은 Java 기본 자료형에 NULL이 전달되는 경우 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("기본 자료형에 대한 NULL 입력 거부")
    void shouldRejectNullForPrimitiveTypes() {

        String json = """
            {
                "passenger_count": null
            }
            """;

        assertThrows(
                IllegalArgumentException.class,
                () -> JsonUtils.fromJson(
                        json,
                        PrimitiveTestDto.class
                )
        );
    }

    // ========================================================
    // 11. 추가 JSON 데이터 입력 테스트
    // ========================================================
    /**
     * 정상적인 JSON 객체 뒤에 별도의 JSON 데이터가 추가된 경우 역직렬화를 거부하는지 검증한다.
     */
    @Test
    @DisplayName("JSON 뒤에 추가된 데이터 입력 거부")
    void shouldRejectTrailingTokens() {

        String json = """
            {
                "passenger_count": 1
            }
            {
                "passenger_count": 2
            }
            """;

        assertThrows(
                IllegalArgumentException.class,
                () -> JsonUtils.fromJson(
                        json,
                        PrimitiveTestDto.class
                )
        );
    }

    // ========================================================
    // 12. 필수 매개변수 검증 테스트
    // ========================================================
    /**
     * JSON 문자열이 NULL인 경우 예외 발생 여부를 검증한다.
     */
    @Test
    @DisplayName("NULL JSON 문자열 입력 거부")
    void shouldRejectNullJsonInput() {

        assertThrows(
                IllegalArgumentException.class,
                () -> JsonUtils.fromJson(
                        null,
                        FlightTestDto.class
                )
        );
    }

    /**
     * JSON 문자열이 비어 있거나 공백인 경우 예외 발생 여부를 검증한다.
     */
    @Test
    @DisplayName("빈 문자열 및 공백 JSON 입력 거부")
    void shouldRejectBlankJsonInput() {

        assertThrows(
                IllegalArgumentException.class,
                () -> JsonUtils.fromJson(
                        "",
                        FlightTestDto.class
                )
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> JsonUtils.fromJson(
                        "   ",
                        FlightTestDto.class
                )
        );
    }

    /**
     * 변환 대상 클래스가 NULL인 경우 예외 발생 여부를 검증한다.
     */
    @Test
    @DisplayName("NULL 변환 대상 클래스 입력 거부")
    void shouldRejectNullTargetClass() {

        assertThrows(
                IllegalArgumentException.class,
                () -> JsonUtils.fromJson("{}", null)
        );
    }

    /**
     * NULL 객체를 직렬화하면 JSON null 문자열이 반환되는지 검증한다.
     */
    @Test
    @DisplayName("NULL 객체의 JSON 직렬화")
    void shouldSerializeNullObject() {

        assertEquals(
                "null",
                JsonUtils.toJson(null)
        );
    }

    // ========================================================
    // 13. Map Key 유지 테스트
    // ========================================================
    /**
     * Map에 직접 지정한 문자열 Key는 snake_case로 자동 변환되지 않는지 검증한다.
     */
    @Test
    @DisplayName("Map 문자열 Key의 원본 형식 유지")
    void shouldPreserveMapKeys() {

        Map<String, Object> data = Map.of(
                "flightId",
                1001L
        );

        String json = JsonUtils.toJson(data);

        JsonNode node = JsonUtils.fromJson(
                json,
                JsonNode.class
        );

        // 직접 지정한 Map Key 유지 확인
        assertTrue(node.has("flightId"));

        // Map Key가 임의로 변환되지 않았는지 확인
        assertFalse(node.has("flight_id"));
    }

    // ========================================================
    // 14. 한글 문자열 변환 테스트
    // ========================================================
    /**
     * 한글 승객 이름 등의 Unicode 문자열이 JSON 변환 과정에서 손상되지 않는지 검증한다.
     */
    @Test
    @DisplayName("한글 문자열 JSON 변환")
    void shouldPreserveKoreanCharacters() {

        Passenger passenger = new Passenger(
                1,
                "김",
                "하늘"
        );

        String json = JsonUtils.toJson(passenger);

        Passenger restoredPassenger = JsonUtils.fromJson(
                json,
                Passenger.class
        );

        // 한글 성 및 이름 유지 확인
        assertEquals("김", restoredPassenger.familyName());
        assertEquals("하늘", restoredPassenger.givenName());

        // 원본 객체와 복원 객체 일치 확인
        assertEquals(passenger, restoredPassenger);
    }

    // ========================================================
    // 15. ReservationRequest JSON 변환 테스트
    // ========================================================
    /**
     * 예약 요청 DTO를 JSON으로 변환하고 다시 복원했을 때 기존 예약 요청 데이터와 일치하는지 검증한다.
     *
     * Handle Payment -> Create Reservation -> SQS Worker 사이의 JSON 데이터 전달 일관성을
     * 검증하기 위한 테스트이다.
     */
    @Test
    @DisplayName("ReservationRequest JSON 변환 일관성 검증")
    void shouldPreserveReservationRequest() {

        // 테스트용 승객 정보 생성
        List<Passenger> passengers = List.of(
                new Passenger(1, "김", "하늘")
        );

        // 테스트용 왕복 항공편 및 좌석 배정 정보 생성
        List<Leg> legs = List.of(
                // 출국편
                new Leg(
                        1001L,
                        List.of(
                                new Assignment(1, "12A")
                        )
                ),
                // 귀국편
                new Leg(
                        1002L,
                        List.of(
                                new Assignment(1, "14A")
                        )
                )
        );

        // 최초 요청 해시 생성 전 예약 객체 구성
        ReservationRequest initialRequest
                = new ReservationRequest(
                        1,
                        "test-request-001",
                        "test-cognito-sub",
                        null,
                        passengers,
                        legs
                );

        // 실제 요청 해시 생성
        String requestHash
                = RequestHashUtils.generateHashHex(initialRequest);

        // 최종 예약 요청 객체 생성
        ReservationRequest originalRequest
                = new ReservationRequest(
                        1,
                        initialRequest.requestId(),
                        initialRequest.cognitoSub(),
                        requestHash,
                        passengers,
                        legs
                );

        // SQS 메시지와 동일한 방식으로 JSON 직렬화
        String json = JsonUtils.toJson(originalRequest);

        // JSON의 공통 필드명 확인
        JsonNode node = JsonUtils.fromJson(
                json,
                JsonNode.class
        );

        assertTrue(node.has("schema_version"));
        assertTrue(node.has("request_id"));
        assertTrue(node.has("cognito_sub"));
        assertTrue(node.has("request_hash"));
        assertTrue(node.has("passengers"));
        assertTrue(node.has("legs"));

        // Worker에서 수신한 것과 동일한 방식으로 역직렬화
        ReservationRequest restoredRequest
                = JsonUtils.fromJson(
                        json,
                        ReservationRequest.class
                );

        // 원본 요청과 복원된 요청이 일치하는지 확인
        assertEquals(originalRequest, restoredRequest);

        // JSON 변환 이후에도 요청 해시가 유효한지 확인
        assertTrue(
                RequestHashUtils.verifyHash(
                        restoredRequest,
                        restoredRequest.requestHash()
                )
        );
    }

    /**
     * 최초 해시 생성 전 requestHash가 NULL인 경우에도 JSON 직렬화 및 역직렬화가 가능한지 검증한다.
     */
    @Test
    @DisplayName("최초 예약 요청의 NULL 해시 유지")
    void shouldPreserveNullReservationRequestHash() {

        ReservationRequest request
                = new ReservationRequest(
                        1,
                        "test-request-002",
                        "test-cognito-sub",
                        null,
                        List.of(
                                new Passenger(1, "김", "하늘")
                        ),
                        List.of(
                                new Leg(
                                        1001L,
                                        List.of(
                                                new Assignment(1, "12A")
                                        )
                                )
                        )
                );

        // 최초 예약 요청을 JSON으로 변환
        String json = JsonUtils.toJson(request);

        JsonNode node = JsonUtils.fromJson(
                json,
                JsonNode.class
        );

        // request_hash 필드가 존재하고 NULL인지 확인
        assertTrue(node.has("request_hash"));
        assertTrue(node.get("request_hash").isNull());

        // JSON을 다시 예약 요청 객체로 변환
        ReservationRequest restoredRequest
                = JsonUtils.fromJson(
                        json,
                        ReservationRequest.class
                );

        // 최초 요청 해시가 NULL 상태로 유지되는지 확인
        assertNull(restoredRequest.requestHash());

        // 원본 예약 데이터 유지 여부 확인
        assertEquals(request, restoredRequest);
    }
}
