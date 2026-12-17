package com.airorca.common.dto;

import java.util.List;

/**
 * ============================================================ Air Orca -
 * Reservation API Request DTO
 * ============================================================
 *
 * 역할: - API Gateway에서 전달받은 예약 요청 데이터 관리 - 프론트엔드 입력 데이터와 내부 예약 데이터 분리
 *
 * 구현 정책: - 프론트엔드에서 전달하는 필드만 포함 - 기본 데이터 검증은 ReservationRequest에 위임
 *
 * 사용 대상: - create_reservation
 */
public record ReservationApiRequest(
        String requestId,
        List<ReservationRequest.Passenger> passengers,
        List<ReservationRequest.Leg> legs
        ) {

}
