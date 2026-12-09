#	MySQL 접속, 예약 조회 SQL, Heartbeat 조회, DB 상태 점검


"""
Air Orca - On-Premises WAS
MySQL Database Connection and Query
"""

import os
from pathlib import Path

import mysql.connector


# ==========================================
# 1. MySQL 데이터베이스 연결
# ==========================================

def get_connection():

    # Docker Secret에서 DB 비밀번호 읽기
    password = Path(
        os.getenv(
            "DB_PASSWORD_FILE",
            "/run/secrets/web_reader_password"
        )
    ).read_text().strip()

    # 비밀번호 파일이 비어 있으면 연결 중단
    if not password:
        raise RuntimeError("DB password secret is empty")

    # 기존 온프레미스 MySQL Replica 연결
    return mysql.connector.connect(
        host=os.getenv("DB_HOST", "mysql-replica"),
        port=int(os.getenv("DB_PORT", "3306")),
        database=os.getenv("DB_NAME", "airline"),
        user=os.getenv("DB_USER", "web_reader"),
        password=password,

        # DB 연결 대기 시간 제한
        connection_timeout=5,

        # 조회 트랜잭션 관리
        autocommit=False,

        # DB 시간은 UTC 기준으로 처리
        time_zone="+00:00",

        # 한글 데이터 지원
        charset="utf8mb4"
    )


# ==========================================
# 2. 예약 조회 SQL
# ==========================================

# reservation      : 예약 원장
# reservation_item : 승객별 예약 상세
# flight           : 항공편 정보
#
# 취소된 구간도 조회할 수 있도록
# seat_no가 NULL인 데이터를 제외하지 않음

RESERVATION_SQL = """
SELECT
    r.pnr,
    r.status AS reservation_status,
    r.version,

    i.passenger_ref,
    i.family_name,
    i.given_name,
    i.seat_no,
    i.booked_fare_krw,
    i.leg_status,

    f.flight_no,
    f.origin_code,
    f.destination_code,
    f.departure_at_utc,
    f.arrival_at_utc,
    f.flight_status

FROM reservation AS r

JOIN reservation_item AS i
    ON i.reservation_id = r.reservation_id

JOIN flight AS f
    ON f.flight_id = i.flight_id

WHERE r.pnr = %s

ORDER BY
    f.departure_at_utc,
    i.passenger_ref,
    i.item_id
"""


# ==========================================
# 3. 복제 Heartbeat 조회 SQL
# ==========================================

# AWS에 직접 연결하지 않고
# 온프레미스에 복제된 Heartbeat 데이터만 조회

HEARTBEAT_SQL = """
SELECT
    stream_id,
    sequence_no,
    source_at_utc,

    TIMESTAMPDIFF(
        SECOND,
        source_at_utc,
        UTC_TIMESTAMP(6)
    ) AS age_seconds

FROM replication_heartbeat

WHERE stream_id = %s
"""


def _heartbeat(cursor):

    cursor.execute(
        HEARTBEAT_SQL,
        (
            os.getenv(
                "HEARTBEAT_STREAM_ID",
                "aurora-to-onprem"
            ),
        )
    )

    return cursor.fetchone()


# ==========================================
# 4. 예약번호(PNR) 기반 예약 조회
# ==========================================

def get_reservation(pnr):

    conn = get_connection()

    try:
        # 예약 정보와 Heartbeat를 동일한
        # 읽기 스냅샷에서 조회
        conn.start_transaction(
            isolation_level="REPEATABLE READ",
            consistent_snapshot=True,
            readonly=True
        )

        # 조회 결과를 Dictionary 형식으로 반환
        with conn.cursor(dictionary=True) as cursor:

            # 파라미터 바인딩을 통한
            # SQL Injection 방지
            cursor.execute(
                RESERVATION_SQL,
                (pnr,)
            )

            rows = cursor.fetchall()

            # 예약 정보 및 복제 신호 반환
            return rows, _heartbeat(cursor)

    finally:

        # 조회 완료 또는 오류 발생 시 DB 연결 종료
        conn.close()


# ==========================================
# 5. 복제 Heartbeat 단독 조회
# ==========================================

def get_heartbeat():

    conn = get_connection()

    try:
        with conn.cursor(dictionary=True) as cursor:
            return _heartbeat(cursor)

    finally:
        conn.close()


# ==========================================
# 6. DB Health Check
# ==========================================

def check_db():

    conn = get_connection()

    try:
        with conn.cursor() as cursor:

            # 실제 업무 테이블 접근 가능 여부 확인
            # 데이터가 없는 상태도 정상으로 판단

            for query in (
                "SELECT 1 FROM reservation LIMIT 1",
                "SELECT 1 FROM reservation_item LIMIT 1",
                "SELECT 1 FROM flight LIMIT 1",
                "SELECT 1 FROM replication_heartbeat LIMIT 1"
            ):

                # SQL Injection 위험이 없는 정적 쿼리이므로
                # 파라미터 바인딩 없이 바로 실행
                cursor.execute(query)
                cursor.fetchall()

        return True

    finally:
        conn.close()
