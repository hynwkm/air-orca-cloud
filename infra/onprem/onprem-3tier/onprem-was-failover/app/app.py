import os
import re
from datetime import timedelta, timezone
from functools import wraps
from pathlib import Path

import db
from flask import Flask, jsonify, request, session
from mysql.connector import Error as MySQLError
from werkzeug.security import check_password_hash


# Docker Secrets
def read_secret(env_name, default_path):
    value = Path(os.getenv(env_name, default_path)).read_text().strip()

    if not value:
        raise RuntimeError(f"Empty secret: {env_name}")

    return value


# Flask 애플리케이션 초기화
app = Flask(__name__)

session_secret = read_secret(
    "SESSION_SECRET_KEY_FILE",
    "/run/secrets/session_secret_key",
)

if len(session_secret) < 32:
    raise RuntimeError("Session secret key is too short")

app.secret_key = session_secret


# 직원 계정 및 환경변수 설정
STAFF_USERNAME = os.getenv("STAFF_USERNAME", "kimdaeri")
STAFF_HASH = read_secret(
    "STAFF_PASSWORD_HASH_FILE",
    "/run/secrets/staff_password_hash",
)

STALE_SECONDS = int(os.getenv("HEARTBEAT_STALE_SECONDS", "30"))
KST = timezone(timedelta(hours=9))


# 세션 보안 설정
app.config.update(
    SESSION_COOKIE_HTTPONLY=True,
    SESSION_COOKIE_SAMESITE="Strict",
    SESSION_COOKIE_SECURE=(
        os.getenv("SESSION_COOKIE_SECURE", "false").lower() == "true"
    ),
    PERMANENT_SESSION_LIFETIME=timedelta(
        minutes=int(os.getenv("SESSION_TIMEOUT_MINUTES", "30"))
    ),
    SESSION_REFRESH_EACH_REQUEST=False,
    MAX_CONTENT_LENGTH=4096,
)


# 로그인 상태 검증
def login_required(func):
    @wraps(func)
    def wrapped(*args, **kwargs):
        if session.get("staff") != STAFF_USERNAME:
            return jsonify(success=False, message="로그인이 필요합니다."), 401

        return func(*args, **kwargs)

    return wrapped


# JSON 요청 검증
def json_body():
    data = request.get_json(silent=True)
    return data if isinstance(data, dict) else None


# UTC를 한국 표준시로 변환
def to_kst(value):
    if value is None:
        return None

    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)

    return value.astimezone(KST).isoformat(timespec="seconds")


# 복제 데이터 최신성 상태 반환
def heartbeat_payload(row):
    if row is None:
        return dict(
            status="UNKNOWN",
            source_at_kst=None,
            age_seconds=None,
        )

    age = row["age_seconds"]

    if age is None or age < 0:
        status = "UNKNOWN"
    elif age > STALE_SECONDS:
        status = "STALE"
    else:
        status = "RECENT"

    return dict(
        status=status,
        stream_id=row["stream_id"],
        sequence_no=row["sequence_no"],
        source_at_kst=to_kst(row["source_at_utc"]),
        age_seconds=age,
    )


# HTTP 응답 보안 설정
@app.after_request
def disable_cache(response):
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Content-Type-Options"] = "nosniff"

    return response


# DB 및 파일 접근 오류 처리
@app.errorhandler(MySQLError)
@app.errorhandler(OSError)
def database_error(error):
    app.logger.warning(
        "Backend access failed: %s",
        type(error).__name__,
    )

    return (
        jsonify(
            success=False,
            message="지금은 조회할 수 없습니다. 잠시 후 다시 시도해 주세요.",
        ),
        503,
    )


# 직원 인증 API
@app.post("/api/login")
def login():
    data = json_body()

    if data is None:
        return jsonify(success=False, message="JSON 요청이 필요합니다."), 400

    username = data.get("username")
    password = data.get("password")

    if (
        not isinstance(username, str)
        or not isinstance(password, str)
        or len(password) > 256
    ):
        return jsonify(success=False, message="잘못된 로그인 요청입니다."), 400

    password_ok = check_password_hash(STAFF_HASH, password)

    if username != STAFF_USERNAME or not password_ok:
        return (
            jsonify(
                success=False,
                message="아이디 또는 비밀번호가 올바르지 않습니다.",
            ),
            401,
        )

    session.clear()
    session.permanent = True
    session["staff"] = STAFF_USERNAME

    return jsonify(success=True, username=STAFF_USERNAME)


# 로그인 세션 확인 API
@app.get("/api/session")
@login_required
def session_status():
    return jsonify(success=True, username=session["staff"])


# 직원 로그아웃 API
@app.post("/api/logout")
def logout():
    if json_body() is None:
        return jsonify(success=False, message="JSON 요청이 필요합니다."), 400

    session.clear()

    return jsonify(success=True, message="로그아웃되었습니다.")


# 예약번호(PNR) 기반 조회 API
@app.post("/api/reservations")
@login_required
def reservation():
    data = json_body()
    pnr = data.get("pnr") if data is not None else None

    if not isinstance(pnr, str) or not re.fullmatch(
        r"[A-Z0-9]{6}",
        pnr.strip().upper(),
        flags=re.ASCII,
    ):
        return (
            jsonify(
                success=False,
                message="영문/숫자 6자리 예약번호를 입력하세요.",
            ),
            400,
        )

    pnr = pnr.strip().upper()

    (rows, heartbeat), db_source = db.get_reservation(pnr)  # pylint: disable=no-value-for-parameter
    freshness = heartbeat_payload(heartbeat)

    notice = "최근 예약하거나 변경한 내역은 반영까지 시간이 걸릴 수 있습니다."

    if not rows:
        return jsonify(
            success=True,
            found=False,
            db_source=db_source,
            message="조회된 예약이 없습니다",
            notice=(
                "예약번호를 다시 확인해 주세요. "
                "최근 접수된 예약은 아직 반영되지 않았을 수 있습니다."
            ),
            heartbeat=freshness,
        )

    items = []

    for row in rows:
        items.append(
            dict(
                passenger_ref=row["passenger_ref"],
                passenger_name=row["family_name"] + row["given_name"],
                seat_no=row["seat_no"],
                booked_fare_krw=row["booked_fare_krw"],
                leg_status=row["leg_status"],
                cancelled=row["leg_status"] == "CANCELLED",
                flight_no=row["flight_no"],
                origin_code=row["origin_code"],
                destination_code=row["destination_code"],
                departure_at_kst=to_kst(row["departure_at_utc"]),
                arrival_at_kst=to_kst(row["arrival_at_utc"]),
                flight_status=row["flight_status"],
            )
        )

    return jsonify(
        success=True,
        found=True,
        db_source=db_source,
        pnr=rows[0]["pnr"],
        reservation_status=rows[0]["reservation_status"],
        version=rows[0]["version"],
        items=items,
        heartbeat=freshness,
        notice=notice,
    )


# 복제 데이터 최신성 조회 API
@app.get("/api/replication/status")
@login_required
def replication_status():
    heartbeat, db_source = db.get_heartbeat()  # pylint: disable=no-value-for-parameter
    return jsonify(
        success=True,
        db_source=db_source,
        heartbeat=heartbeat_payload(heartbeat),
    )


# WAS 및 DB Health Check
@app.get("/health")
def health():
    db.check_db()  # pylint: disable=no-value-for-parameter

    return jsonify(status="ok", database="ok")
