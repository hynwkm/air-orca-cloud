/* 항공편 검색 결과와 좌석 및 운임 정보를 프론트엔드 응답 규격에 맞게 관리하는 DTO */
package com.airorca.dto;

import java.time.LocalDate;
import java.util.List;

/**
 * ============================================================ Air Orca -
 * Flight Search Response DTO
 * ============================================================
 *
 * 역할: - FlightRepository에서 조회한 항공편 목록을 관리 - 기존 프론트엔드의 항공편 검색 응답 필드명 유지 - Common
 * Layer의 ApiResponse 및 JsonUtils를 통해 JSON으로 변환
 *
 * 구현 정책: - Java 21 record를 사용하여 불변 객체 구성 - 검색 결과가 없으면 {"flights":[]} 반환 - DB
 * 조회, 좌석 집계 및 시간대 변환은 Repository에서 수행
 */
public record FlightSearchResponse(
        // 검색 조건에 해당하는 항공편 목록
        List<Flight> flights
        ) {

    // ========================================================
    // 1. 검색 결과 목록 관리
    // ========================================================
    /**
     * 검색 결과 목록을 불변 리스트로 관리한다.
     *
     * @throws NullPointerException 목록 또는 목록의 요소가 null인 경우
     */
    public FlightSearchResponse {

        // 빈 목록은 허용하되 null 목록 및 null 요소는 허용하지 않는다.
        // 원본 목록이 변경되어도 응답 데이터는 변경되지 않는다.
        flights = List.copyOf(flights);
    }

    // ========================================================
    // 2. 개별 항공편 응답 데이터
    // ========================================================
    /**
     * 검색 결과에 포함되는 항공편 한 건을 표현한다.
     *
     * 프론트엔드 app/main.js의 필드명을 유지한다. 모든 필드명은 Common Layer의 SNAKE_CASE 설정으로도 변경되지
     * 않는다.
     */
    public record Flight(
            // DB의 flight_id: 좌석 조회 및 예약 처리에 사용하는 숫자형 ID
            long id,
            // DB의 flight_no: 고객에게 표시하는 항공편명
            String number,
            // 출발 공항 코드 (origin_code)
            String from,
            // 도착 공항 코드 (destination_code)
            String to,
            // 출발 공항 현지 기준 출발일 (YYYY-MM-DD)
            LocalDate date,
            // 출발 공항 현지 기준 출발 시각 (HH:mm)
            String departure,
            // 도착 공항 현지 기준 도착 시각 (HH:mm)
            String arrival,
            // 항공기 기종: DB에 컬럼이 없으므로 기존 노선별 매핑 사용
            String model,
            // flight_seat에 실제 등록된 전체 좌석 수
            int capacity,
            // 판매가 허용되고 확정 예약에 배정되지 않은 좌석 수
            int available,
            // 판매 가능한 좌석 중 최저 운임 (원)
            // 매진 시 null 반환: 프론트엔드에서 0원으로 표시하지 않도록 처리 필요
            Long fare,
            // 판매 차단 좌석 수 (BLOCKED 상태 우선 적용)
            int blocked,
            // 차단되지 않은 좌석 중 확정 예약에 배정된 좌석 수
            // GetSeatAvailability의 BOOKED 상태 판단 기준과 동일
            int confirmed
            ) {

        // SQL 조회 결과를 그대로 관리하며 별도의 좌석 계산은 하지 않는다.
    }
}
