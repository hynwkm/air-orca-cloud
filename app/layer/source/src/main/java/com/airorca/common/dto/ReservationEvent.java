package com.airorca.common.dto;

/**
 * ============================================================ Air Orca -
 * Reservation Event DTO
 * ============================================================
 *
 * 역할: - SQS FIFO 예약 이벤트 데이터 구조 통일 - 예약 요청 및 결제 완료 이벤트 구분
 *
 * 사용 대상: - create_reservation - handle_payment - process_reservation
 */
public record ReservationEvent(
        EventType eventType,
        String requestId,
        String cognitoSub,
        String requestHash,
        String confirmationTokenHash,
        ReservationRequest reservation
        ) {

    /**
     * SQS 이벤트 유형
     */
    public enum EventType {
        RESERVATION_REQUESTED,
        PAYMENT_SUCCEEDED
    }
}
