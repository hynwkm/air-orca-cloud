# MySQL 접속, 예약 조회 SQL, Heartbeat 조회, DB 상태 점검


"""
Air Orca - On-Premises WAS
MySQL Database Connection and Query
"""

import logging
import os
from collections.abc import Callable
from contextlib import suppress
from functools import wraps
from pathlib import Path
from typing import Any, Concatenate, ParamSpec, TypeVar

import mysql.connector
from mysql.connector.errors import (
    ConnectionTimeoutError,
    ReadTimeoutError,
    WriteTimeoutError,
)

_P = ParamSpec("_P")
_R = TypeVar("_R")


# ==========================================
# 1. MySQL 데이터베이스 연결
# ==========================================


def get_connection(target="aws"):

    # AWS와 온프레미스의 계정/비밀번호를 별도로 사용한다.
    is_aws = target == "aws"
    host = (
        os.getenv("AWS_DB_HOST", "").strip()
        if is_aws
        else os.getenv("DB_HOST", "mysql-replica")
    )
    if is_aws and not host:
        return None
    try:
        password = (
            Path(
                os.getenv(
                    "AWS_DB_PASSWORD_FILE" if is_aws else "DB_PASSWORD_FILE",
                    (
                        "/run/aws-secrets/orca_staff_password.txt"
                        if is_aws
                        else "/run/secrets/web_reader_password"
                    ),
                )
            )
            .read_text()
            .strip()
        )
    except FileNotFoundError:
        if is_aws:
            return None
        raise

    # AWS 미설정이면 온프레미스를 사용한다. 로컬 비밀번호는 필수다.
    if not password:
        if is_aws:
            return None
        raise RuntimeError("DB password secret is empty")

    # Proxy는 ACM 인증서를 사용하므로 OS의 공인 CA 저장소로 검증한다.
    tls = (
        dict(
            ssl_ca="/etc/ssl/certs/ca-certificates.crt",
            ssl_verify_cert=True,
            ssl_verify_identity=True,
        )
        if is_aws
        else {}
    )

    return mysql.connector.connect(
        host=host,
        port=3306 if is_aws else int(os.getenv("DB_PORT", "3306")),
        database=os.getenv("DB_NAME", "airline"),
        user="orca_staff" if is_aws else os.getenv("DB_USER", "web_reader"),
        password=password,
        # 연결뿐 아니라 조회 도중의 응답 대기도 제한한다.
        connection_timeout=3,
        read_timeout=5,
        write_timeout=5,
        use_pure=True,
        # 조회 트랜잭션 관리
        autocommit=False,
        # DB 시간은 UTC 기준으로 처리
        time_zone="+00:00",
        # 한글 데이터 지원
        charset="utf8mb4",
        **tls,
    )


def _read_with_failover(
    query: Callable[Concatenate[Any, _P], _R] | None = None,
    *,
    include_source: bool = False,
):
    """조회 전체를 재시도한다. 쓰기 작업에는 사용하지 않는다."""

    def decorator(
        fn: Callable[Concatenate[Any, _P], _R],
    ) -> Callable[_P, Any]:
        @wraps(fn)
        def run(*args: _P.args, **kwargs: _P.kwargs) -> Any:
            for target in ("aws", "onprem"):
                conn = None
                try:
                    conn = get_connection(target)
                    if conn is None:
                        continue
                    result = fn(conn, *args, **kwargs)
                    return (result, target) if include_source else result
                except mysql.connector.Error as error:
                    unavailable = error.errno in {
                        1040,
                        1053,
                        2002,
                        2003,
                        2005,
                        2006,
                        2013,
                        2055,
                        4031,
                        9501,
                    } or isinstance(
                        error,
                        (ConnectionTimeoutError, ReadTimeoutError, WriteTimeoutError),
                    )
                    # 인증/권한/SQL/인증서 오류는 설정 오류이므로 그대로 알린다.
                    if target == "onprem" or not unavailable:
                        raise
                    logging.getLogger(__name__).warning(
                        "AWS DB unavailable; retrying read on on-premises (errno=%s)",
                        error.errno,
                    )
                finally:
                    if conn is not None:
                        # 끊어진 연결의 정리 오류로 전환을 중단하지 않는다.
                        with suppress(mysql.connector.Error, OSError):
                            conn.close()
            raise RuntimeError("No database connection is configured")

        return run

    if query is not None:
        return decorator(query)
    return decorator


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

# 예약 조회와 같은 DB에서 Heartbeat를 읽는다.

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
        HEARTBEAT_SQL, (os.getenv("HEARTBEAT_STREAM_ID", "aurora-to-onprem"),)
    )

    return cursor.fetchone()


# ==========================================
# 4. 예약번호(PNR) 기반 예약 조회
# ==========================================


@_read_with_failover(include_source=True)
def get_reservation(conn, pnr):
    # 재시도 시 예약 정보와 Heartbeat 모두 새 DB의 동일 스냅샷에서 읽는다.
    conn.start_transaction(
        isolation_level="REPEATABLE READ", consistent_snapshot=True, readonly=True
    )
    with conn.cursor(dictionary=True) as cursor:
        cursor.execute(RESERVATION_SQL, (pnr,))
        rows = cursor.fetchall()
        return rows, _heartbeat(cursor)


# ==========================================
# 5. 복제 Heartbeat 단독 조회
# ==========================================


@_read_with_failover(include_source=True)
def get_heartbeat(conn):
    with conn.cursor(dictionary=True) as cursor:
        return _heartbeat(cursor)


# ==========================================
# 6. DB Health Check
# ==========================================


@_read_with_failover
def check_db(conn):
    # AWS 또는 대체 DB에서 실제 업무 테이블을 조회할 수 있어야 정상이다.
    with conn.cursor() as cursor:
        for query in (
            "SELECT 1 FROM reservation LIMIT 1",
            "SELECT 1 FROM reservation_item LIMIT 1",
            "SELECT 1 FROM flight LIMIT 1",
            "SELECT 1 FROM replication_heartbeat LIMIT 1",
        ):
            cursor.execute(query)
            cursor.fetchall()
    return True
