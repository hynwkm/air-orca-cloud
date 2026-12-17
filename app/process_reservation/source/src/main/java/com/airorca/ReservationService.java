/* 예약 요청의 멱등성 검증, 좌석 배정 및 DB 트랜잭션을 제어하는 서비스 클래스 */
package com.airorca;

import java.sql.Connection;
import java.sql.SQLException;
import java.sql.Savepoint;
import java.util.Objects;

import com.airorca.common.dto.ReservationRequest;
import com.airorca.dto.ReservationResult;
import com.airorca.exception.SeatConflictException;

/**
 * ============================================================ Air Orca -
 * Reservation Service
 * ============================================================
 *
 * 역할: - 동일 요청의 중복 예약 방지 및 최종 상태 결정 - 항공편과 좌석 검증, 예약 원장 및 상세, 업무 로그 저장 제어 - 동일
 * Connection을 이용한 Commit, Rollback 및 자원 반환
 *
 * 구현 정책: - Handler에서 입력값 및 요청 해시 검증을 완료한 요청만 전달받음 - 기존 booking_request 상태 및 DB
 * 제약조건 사용 - 업무 실패는 최종 상태 저장 후 정상 종료 - 시스템 오류는 전체 Rollback 후 호출부로 전달하여 SQS 재시도
 */
public final class ReservationService {

    // ========================================================
    // 1. Repository 설정
    // ========================================================
    private final ReservationRepository repository;

    public ReservationService() {
        this(new ReservationRepository());
    }

    // Handler 및 테스트에서 Repository를 주입할 수 있다.
    ReservationService(ReservationRepository repository) {
        this.repository = Objects.requireNonNull(repository, "repository");
    }

    // ========================================================
    // 2. 예약 처리 및 트랜잭션 관리
    // ========================================================
    /**
     * 검증된 SQS 예약 요청을 처리한다. 반환값 없이 종료하며, 정상 종료는 최종 상태의 Commit을 의미한다. 이미 처리된 요청은
     * 기존 결과를 유지한다.
     *
     * @param request Handler에서 해시 검증을 마친 예약 요청
     * @throws SQLException DB 처리 실패 또는 등록 요청 불일치
     */
    void process(ReservationRequest request) throws SQLException {

        Objects.requireNonNull(request, "request");

        // Common Layer를 통해 생성된 Writer Connection을 사용한다.
        // 모든 Repository 메서드에 동일한 Connection을 전달한다.
        try (Connection db = repository.openConnection()) {

            // 자동 커밋을 해제하여 예약 처리 전체를 하나의 트랜잭션으로 묶는다.
            db.setAutoCommit(false);

            try {

                // 요청 행을 잠그고 사전 등록된 사용자, 요청 ID 및 해시를 확인한다.
                String status = repository.lockBooking(db, request);

                switch (status) {

                    case "CONFIRMED", "SEAT_CONFLICT", "FAILED" -> {

                        // SQS 메시지가 재수신되어도 최종 처리 결과를 변경하지 않는다.
                        // Commit으로 잠금을 해제한 뒤 정상 종료한다.
                        db.commit();

                        return;
                    }

                    case "PENDING" -> {

                        // 아직 처리되지 않은 요청만 신규 예약을 진행한다.
                    }

                    default ->
                        throw new SQLException(
                                "Unexpected booking status."
                        );
                }

                // 요청 행 잠금 이후에 저장점을 생성한다.
                // 좌석 충돌로 부분 INSERT를 되돌려도 기존 요청 행 잠금은 유지된다.
                Savepoint reservationStart = db.setSavepoint();

                ReservationResult result;

                try {

                    result = processPending(db, request);

                } catch (SeatConflictException conflict) {

                    // 예약 원장 또는 일부 상세가 저장된 경우에도 모두 되돌린다.
                    // 전체 Rollback 대신 저장점으로 복귀하여 다른 Worker가
                    // 동일 요청을 먼저 처리하는 경쟁 상황을 방지한다.
                    db.rollback(reservationStart);

                    result = ReservationResult.seatConflict(
                            request.requestId()
                    );
                }

                // CONFIRMED, SEAT_CONFLICT 또는 FAILED 상태를 저장한다.
                // 기존 요청이 PENDING인 경우에만 갱신하며 토큰은 변경하지 않는다.
                repository.updateBooking(db, request, result);

                // 예약 데이터 및 요청 상태를 함께 확정한다.
                // 저장점은 트랜잭션 종료 시 자동으로 해제된다.
                db.commit();

            } catch (SQLException | RuntimeException failure) {

                // DB 장애, Deadlock, Lock Timeout, JSON 변환 오류 등의
                // 시스템 실패는 최종 업무 실패로 변경하지 않는다.
                rollbackOnFailure(db, failure);

                // Commit 응답이 유실된 경우에도 예외를 전달한다.
                // 재수신 시 lockBooking에서 실제 최종 상태를 다시 확인한다.
                throw failure;
            }

            // Connection은 재사용하지 않고 try-with-resources에서 닫는다.
            // 실패 시 setAutoCommit(true)로 미확정 변경을 커밋하지 않는다.
        }
    }

    // ========================================================
    // 3. PENDING 예약 요청 처리
    // ========================================================
    private ReservationResult processPending(
            Connection db, ReservationRequest request)
            throws SQLException, SeatConflictException {

        // 모든 항공편이 존재하고 운항 예정이며 출발 전인지 확인한다.
        // 업무 조건 불충족 시 예약 데이터를 생성하지 않는다.
        if (!repository.lockFlights(db, request)) {

            return ReservationResult.failed(request.requestId());
        }

        // 전체 승객 및 구간의 좌석을 잠그고 실제 판매 상태와 운임을 확인한다.
        // 좌석 충돌은 SeatConflictException으로 상위 트랜잭션 처리부에 전달된다.
        var seats = repository.lockSeats(db, request);

        // 좌석 잠금 대기 중 출발 시간이 지났을 가능성을 고려하여 재검증한다.
        // 이미 확보한 항공편 잠금은 유지되며 UTC 기준으로 다시 판단한다.
        if (!repository.lockFlights(db, request)) {

            return ReservationResult.failed(request.requestId());
        }

        // 모든 검증을 통과한 후에만 PNR과 예약 원장을 생성한다.
        ReservationResult result
                = repository.insertReservation(db, request);

        // 승객별 및 구간별 예약 상세를 모두 저장한다.
        // UNIQUE 충돌 시 일부 INSERT까지 저장점으로 되돌린다.
        repository.insertItems(
                db,
                result.reservationId(),
                seats
        );

        // 예약 업무 로그를 같은 트랜잭션 내에 저장한다.
        repository.insertOperationLog(
                db,
                request,
                result,
                seats
        );

        // 아직 Commit 전이며 호출부에서 요청 상태까지 저장한 후 확정한다.
        return result;
    }

    // ========================================================
    // 4. 시스템 오류 발생 시 전체 Rollback
    // ========================================================
    private static void rollbackOnFailure(
            Connection db, Throwable failure) {

        try {

            db.rollback();

        } catch (SQLException | RuntimeException rollbackFailure) {

            // Rollback 자체가 실패해도 최초 오류가 사라지지 않도록 보존한다.
            // 호출부에서는 내부 SQL 오류와 개인정보를 로그에 노출하지 않는다.
            if (failure != rollbackFailure) {

                failure.addSuppressed(rollbackFailure);
            }
        }
    }
}
