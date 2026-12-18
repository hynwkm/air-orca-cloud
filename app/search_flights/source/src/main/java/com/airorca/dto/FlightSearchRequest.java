/* 항공편 검색에 필요한 출발지, 도착지, 출발일을 관리하고 입력값의 유효성을 검증 */

 /* 항공편 검색에 필요한 출발지, 도착지, 출발일을 관리하고 입력값의 유효성을 검증 */
package com.airorca.dto;

import java.time.LocalDate;
import java.time.format.DateTimeParseException;
import java.util.Locale;
import java.util.Map;

/**
 * ============================================================ Air Orca -
 * Flight Search Request DTO
 * ============================================================
 *
 * 역할: - API Gateway의 검색 파라미터를 하나의 객체로 관리 - 공항 코드 정규화 및 검색 조건 유효성 검증 -
 * FlightRepository에 검증된 검색 조건 전달
 *
 * 구현 정책: - Java 21 record를 사용하여 불변 객체 구성 - API Gateway의 Query String 이름 유지 - 실제
 * 운항 노선 및 판매 가능 여부는 DB에서 확인
 */
public record FlightSearchRequest(
        // 출발 공항 코드
        String originCode,
        // 도착 공항 코드
        String destinationCode,
        // 출발 공항 현지 기준 검색일
        LocalDate departureDate
        ) {

    // ========================================================
    // 1. 검색 요청 형식 정의
    // ========================================================
    // 공항 코드는 영문 3자리만 허용
    private static final String AIRPORT_CODE_PATTERN
            = "[A-Za-z]{3}";

    // 출발일은 YYYY-MM-DD 형식만 허용
    private static final String DATE_PATTERN
            = "[0-9]{4}-[0-9]{2}-[0-9]{2}";

    /**
     * FlightSearchRequest Compact Constructor
     *
     * 검색 요청 객체 생성 시 공항 코드와 출발일을 검증한다.
     *
     * @throws IllegalArgumentException 검색 조건이 유효하지 않은 경우
     */
    public FlightSearchRequest {

        // 출발지 및 도착지 공항 코드 정규화
        originCode = normalizeAirportCode(
                originCode,
                "origin_code"
        );

        destinationCode = normalizeAirportCode(
                destinationCode,
                "destination_code"
        );

        // 동일한 출발지와 도착지는 허용하지 않는다.
        if (originCode.equals(destinationCode)) {

            throw new IllegalArgumentException(
                    "Origin and destination must be different."
            );
        }

        // 필수 출발일 및 MySQL DATE의 지원 연도 범위 검증
        if (departureDate == null
                || departureDate.getYear() < 1000
                || departureDate.getYear() > 9999) {

            throw new IllegalArgumentException(
                    "departure_date must be a valid date "
                    + "between years 1000 and 9999."
            );
        }
    }

    // ========================================================
    // 2. API Gateway 검색 요청 변환
    // ========================================================
    /**
     * Query String을 검색 요청 DTO로 변환한다.
     *
     * @param parameters API Gateway Query String 파라미터
     * @return 검증 및 정규화가 완료된 검색 요청 객체
     * @throws IllegalArgumentException 필수 입력 누락 또는 형식 오류
     */
    public static FlightSearchRequest fromQueryParameters(
            Map<String, String> parameters) {

        // Query String이 없는 요청은 검색할 수 없다.
        if (parameters == null || parameters.isEmpty()) {

            throw new IllegalArgumentException(
                    "Query parameters are required."
            );
        }

        // 기존 API Gateway 및 프론트엔드의 필드명과 일치
        String originCode
                = parameters.get("origin_code");

        String destinationCode
                = parameters.get("destination_code");

        String departureDate
                = parameters.get("departure_date");

        // 생성자에서 공항 코드와 출발일의 최종 검증을 수행한다.
        return new FlightSearchRequest(
                originCode,
                destinationCode,
                parseDepartureDate(departureDate)
        );
    }

    // ========================================================
    // 3. 공항 코드 정규화 및 검증
    // ========================================================
    /**
     * 공항 코드의 양끝 공백을 제거하고 대문자로 변환한다.
     *
     * @param value 입력된 공항 코드
     * @param fieldName API 파라미터 이름
     * @return 정규화된 공항 코드
     * @throws IllegalArgumentException 공항 코드 형식 오류
     */
    private static String normalizeAirportCode(
            String value,
            String fieldName) {

        // 필수 파라미터 누락 및 빈 문자열 검증
        if (value == null || value.isBlank()) {

            throw new IllegalArgumentException(
                    fieldName + " must not be blank."
            );
        }

        // 양끝 공백 제거 (NUL 문자는 제거하지 않음)
        String normalized = value.strip();

        // 영문 3자리 이외의 숫자, 특수문자, NUL 등은 거부한다.
        // 대문자 변환 전에 검사하여 비 ASCII 문자의 변환도 방지한다.
        if (!normalized.matches(AIRPORT_CODE_PATTERN)) {

            throw new IllegalArgumentException(
                    fieldName + " must contain exactly "
                    + "three ASCII letters."
            );
        }

        // Lambda 실행 환경의 기본 Locale에 영향을 받지 않도록 처리
        return normalized.toUpperCase(Locale.ROOT);
    }

    // ========================================================
    // 4. 출발일 변환 및 검증
    // ========================================================
    /**
     * YYYY-MM-DD 문자열을 LocalDate 객체로 변환한다.
     *
     * @param value 출발 공항 현지 기준 검색일
     * @return 변환된 날짜 객체
     * @throws IllegalArgumentException 날짜 누락 또는 형식 오류
     */
    private static LocalDate parseDepartureDate(
            String value) {

        // 필수 출발일 누락 검증
        if (value == null || value.isBlank()) {

            throw new IllegalArgumentException(
                    "departure_date must not be blank."
            );
        }

        // API에서 정의한 날짜 문자열 형식 검증
        if (!value.matches(DATE_PATTERN)) {

            throw new IllegalArgumentException(
                    "departure_date must use YYYY-MM-DD format."
            );
        }

        try {

            // 존재하지 않는 날짜도 거부한다.
            // 예: 2026-02-30
            //
            // 실제 운항 및 출발 시각 조건은 Repository에서 확인한다.
            return LocalDate.parse(value);

        } catch (DateTimeParseException exception) {

            // 원본 사용자 입력을 외부 오류 메시지에 포함하지 않는다.
            throw new IllegalArgumentException(
                    "departure_date must be a valid calendar date."
            );
        }
    }
}
