/* 좌석 배정 불가에 따른 업무 실패를 DB 시스템 오류와 구분하는 예외 클래스 */

package com.airorca.exception;

import java.util.Objects;

/**
 * ============================================================
 * Air Orca - Seat Conflict Exception
 * ============================================================
 *
 * 역할:
 * - 미등록, 판매 차단 및 이미 배정된 좌석을 업무 오류로 구분
 * - ReservationService에서 SEAT_CONFLICT 결과를 생성할 수 있도록 지원
 *
 * 구현 정책:
 * - Checked Exception을 사용하여 호출부에서 명시적으로 처리
 * - DB 연결 실패, Deadlock 및 Lock Timeout에는 사용하지 않음
 * - 승객 개인정보, 좌석 정보 및 내부 SQL 오류를 메시지에 포함하지 않음
 * - DB 상태 변경 및 SQS 메시지 삭제는 직접 수행하지 않음
 */
public final class SeatConflictException extends Exception {

    // 예외 클래스의 직렬화 버전 식별자
    private static final long serialVersionUID = 1L;


    // ========================================================
    // 1. 좌석 충돌 원인 정의
    // ========================================================

    /**
     * Worker 내부에서 좌석 충돌의 원인을 구분한다.
     * 모든 원인은 동일한 최종 DB 상태인 SEAT_CONFLICT로 처리한다.
     */
    public enum Reason {

        // 해당 항공편에 요청한 좌석이 존재하지 않음
        SEAT_NOT_FOUND,

        // flight_seat.sale_status가 BLOCKED인 좌석
        SEAT_BLOCKED,

        // reservation_item에 이미 확정 배정된 좌석
        SEAT_ALREADY_BOOKED
    }

    // 내부 업무 오류 원인 (DB에 신규 컬럼을 추가하지 않음)
    private final Reason reason;


    // ========================================================
    // 2. 예외 생성
    // ========================================================

    /**
     * 좌석 배정 불가가 확인되었을 때 생성한다.
     * 메시지는 고정 문자열로 유지하고 상세 요청 데이터는 포함하지 않는다.
     *
     * @param reason 확인된 좌석 충돌 원인
     */
    public SeatConflictException(Reason reason) {

        super("Requested seat is unavailable.");

        // 충돌 원인이 누락된 예외 객체 생성을 방지한다.
        this.reason = Objects.requireNonNull(reason, "reason");
    }


    // ========================================================
    // 3. 좌석 충돌 원인 반환
    // ========================================================

    /**
     * ReservationService에서 필요한 경우 내부 오류 원인을 확인한다.
     * 외부 응답은 ReservationResult의 공통 SEAT_CONFLICT 형식을 사용한다.
     *
     * @return 좌석 충돌 원인
     */
    public Reason getReason() {

        return reason;
    }
}