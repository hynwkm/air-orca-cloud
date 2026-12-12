/* Jackson 라이브러리를 이용하여 Java 객체와 JSON 문자열 간의 변환을 담당하는 공통 유틸리티 클래스 */

package com.airorca.common;

import com.fasterxml.jackson.annotation.JsonInclude;
import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.PropertyNamingStrategies;
import com.fasterxml.jackson.databind.SerializationFeature;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;

import java.util.TimeZone;

/**
 * ============================================================
 * Air Orca - Common JSON Utility
 * ============================================================
 *
 * 역할:
 * - Java 객체를 JSON 문자열로 변환
 * - JSON 문자열을 Java 객체로 변환
 * - Lambda 간 JSON 데이터 형식 통일
 * - API Gateway 응답 및 SQS 메시지 JSON 처리
 *
 * 공통 JSON 규칙:
 * - Java 필드명: camelCase
 * - JSON 필드명: snake_case
 * - NULL 필드 및 빈 배열 유지
 * - 날짜 및 시간: ISO 8601 형식
 * - 시간대가 있는 날짜 및 시간: UTC 기준
 *
 * 사용 대상:
 * - search_flights
 * - get_seat_availability
 * - create_reservation
 * - process_reservation
 * - handle_payment
 */
public final class JsonUtils {

    /**
     * 공통 ObjectMapper 객체
     *
     * Lambda 실행 환경에서 반복 생성하지 않고 재사용한다.
     * 초기 설정 완료 이후에는 설정을 변경하지 않는다.
     */
    private static final ObjectMapper OBJECT_MAPPER = createObjectMapper();


    /**
     * 유틸리티 클래스의 인스턴스 생성 방지
     *
     * 모든 기능을 static 메서드로 제공한다.
     */
    private JsonUtils() {
    }


    /**
     * 공통 ObjectMapper 생성 및 초기 설정
     *
     * @return 공통 JSON 변환 규칙이 적용된 ObjectMapper
     */
    private static ObjectMapper createObjectMapper() {

        ObjectMapper mapper = new ObjectMapper();


        // ====================================================
        // 1. JSON 필드명 설정
        // ====================================================

        // Java의 camelCase 필드명을 JSON의 snake_case로 변환
        // 예: flightId -> flight_id
        // 예: fareKrw -> fare_krw
        mapper.setPropertyNamingStrategy(
            PropertyNamingStrategies.SNAKE_CASE
        );


        // ====================================================
        // 2. NULL 및 빈 데이터 처리
        // ====================================================

        // NULL 필드와 빈 배열을 JSON 결과에 포함
        // 예: min_fare_krw: null
        // 예: flights: []
        mapper.setSerializationInclusion(
            JsonInclude.Include.ALWAYS
        );


        // ====================================================
        // 3. Java 날짜 및 시간 처리
        // ====================================================

        // LocalDate, LocalDateTime, Instant 등 Java Time API 지원
        mapper.registerModule(new JavaTimeModule());

        // 날짜 및 시간을 숫자 Timestamp 대신 ISO 8601로 출력
        mapper.disable(
            SerializationFeature.WRITE_DATES_AS_TIMESTAMPS
        );

        // 날짜 및 시간 변환에 사용할 기본 시간대를 UTC로 설정
        mapper.setTimeZone(TimeZone.getTimeZone("UTC"));

        // 시간대가 있는 날짜 및 시간 직렬화 시
        // ObjectMapper에 설정된 UTC 시간대를 적용
        mapper.enable(
            SerializationFeature.WRITE_DATES_WITH_CONTEXT_TIME_ZONE
        );

        // 시간대가 있는 날짜 및 시간 역직렬화 시
        // ObjectMapper의 시간대 설정을 적용
        mapper.enable(
            DeserializationFeature.ADJUST_DATES_TO_CONTEXT_TIME_ZONE
        );


        // ====================================================
        // 4. JSON 출력 형식 설정
        // ====================================================

        // 불필요한 들여쓰기 및 줄바꿈 제거
        // API 응답 및 SQS 메시지 크기 최소화
        mapper.disable(
            SerializationFeature.INDENT_OUTPUT
        );


        // ====================================================
        // 5. JSON 역직렬화 검증
        // ====================================================

        // DTO에 정의되지 않은 필드가 전달되면 예외 발생
        // 잘못된 요청 필드 및 메시지 규격 불일치 확인
        mapper.enable(
            DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES
        );

        // int, long 등 기본 자료형에 NULL이 전달되는 경우
        // 0 등의 기본값으로 자동 변환하지 않고 예외 발생
        mapper.enable(
            DeserializationFeature.FAIL_ON_NULL_FOR_PRIMITIVES
        );

        // 정상적인 JSON 데이터 뒤에 추가 데이터가 존재하면 거부
        mapper.enable(
            DeserializationFeature.FAIL_ON_TRAILING_TOKENS
        );


        return mapper;
    }


    /**
     * Java 객체를 JSON 문자열로 변환
     *
     * 사용 예:
     * String json = JsonUtils.toJson(response);
     *
     * @param value JSON으로 변환할 Java 객체
     * @return 변환된 JSON 문자열
     * @throws IllegalArgumentException JSON 변환 실패 시 발생
     */
    public static String toJson(Object value) {

        try {

            // 공통 ObjectMapper를 이용하여 JSON 직렬화 수행
            // value가 null인 경우 JSON 문자열 "null" 반환
            return OBJECT_MAPPER.writeValueAsString(value);

        } catch (JsonProcessingException e) {

            // 민감한 데이터가 노출되지 않도록
            // 예외 메시지에 원본 객체를 직접 포함하지 않음
            throw new IllegalArgumentException(
                "Failed to serialize object to JSON.",
                e
            );
        }
    }


    /**
     * JSON 문자열을 지정한 Java 객체로 변환
     *
     * 사용 예:
     * ReservationRequest request =
     *     JsonUtils.fromJson(json, ReservationRequest.class);
     *
     * @param json 변환할 JSON 문자열
     * @param type 변환 대상 Java 클래스
     * @param <T> 변환 대상 객체의 자료형
     * @return JSON에서 변환된 Java 객체
     * @throws IllegalArgumentException 잘못된 입력 또는 변환 실패 시 발생
     */
    public static <T> T fromJson(String json, Class<T> type) {

        // JSON 문자열 누락 및 공백 검증
        if (json == null || json.isBlank()) {
            throw new IllegalArgumentException(
                "JSON input must not be blank."
            );
        }

        // 변환 대상 클래스 누락 검증
        if (type == null) {
            throw new IllegalArgumentException(
                "Target class must not be null."
            );
        }

        try {

            // 공통 ObjectMapper를 이용하여 JSON 역직렬화 수행
            return OBJECT_MAPPER.readValue(json, type);

        } catch (JsonProcessingException e) {

            // 원본 JSON에는 개인정보 및 인증 정보가
            // 포함될 수 있으므로 오류 메시지에 직접 포함하지 않음
            throw new IllegalArgumentException(
                "Failed to deserialize JSON to object.",
                e
            );
        }
    }
}