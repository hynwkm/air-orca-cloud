#Flask 실행, 직원 인증, 세션 관리, 예약 조회 API, 로그아웃

"""
Air Orca - On-Premises WAS
Flask Application

직원 인증, 세션 관리, 예약 조회 API,
로그아웃 및 Health Check를 담당한다.
"""

import os
import re

from datetime import timedelta, timezone
from functools import wraps
from pathlib import Path

from flask import Flask, jsonify, request, session
from mysql.connector import Error as MySQLError
from werkzeug.security import check_password_hash

# 동일 디렉터리에 위치한 DB 모듈 불러오기
import db


# ==========================================
# 1. Docker Secrets 읽기
# ==========================================

def read_secret(env_name, default_path):

    value = Path(
        os.getenv(env_name, default_path)
    ).read_text().strip()

    # Secret 파일이 비어 있으면 WAS 실행 중단
    if not value:
        raise RuntimeError(f"Empty secret: {env_name}")

    return value


# ==========================================
# 2. Flask 애플리케이션 초기화
# ==========================================

app = Flask(__name__)

# 세션 서명용 Secret Key
app.secret_key = read_secret(
    "SESSION_SECRET_KEY_FILE",
    "/run/secrets/session_secret_key"
)

# 너무 짧은 세션 키 사용 방지
if len(app.secret_key) < 32:
    raise RuntimeError("Session secret key is too short")


# ==========================================
# 3. 직원 계정 및 환경변수 설정
# ==========================================

# 사전에 등록된 시연용 직원 계정
STAFF_USERNAME = os.getenv(
    "STAFF_USERNAME",
    "kimdaeri"
)

# 평문 비밀번호 대신 해시값 사용
STAFF_HASH = read_secret(
    "STAFF_PASSWORD_HASH_FILE",
    "/run/secrets/staff_password_hash"
)

# Heartbeat 최신성 경고 기준
STALE_SECONDS = int(
    os.getenv("HEARTBEAT_STALE_SECONDS", "30")
)

# 한국 표준시
KST = timezone(timedelta(hours=9))


# ==========================================
# 4. 세션 보안 설정
# ==========================================

app.config.update(

    # JavaScript에서 세션 쿠키 직접 접근 제한
    SESSION_COOKIE_HTTPONLY=True,

    # 외부 사이트에서 세션 쿠키 전송 제한
    SESSION_COOKIE_SAMESITE="Strict",

    # HTTPS 운영 시 true로 설정
    # HTTP 시연 환경에서는 false
    SESSION_COOKIE_SECURE=(
        os.getenv(
            "SESSION_COOKIE_SECURE",
            "false"
        ).lower() == "true"
    ),

    # 로그인 세션 만료 시간
    PERMANENT_SESSION_LIFETIME=timedelta(
        minutes=int(
            os.getenv(
                "SESSION_TIMEOUT_MINUTES",
                "30"
            )
        )
    ),

    # 일반 조회 요청마다 세션을 연장하지 않음
    SESSION_REFRESH_EACH_REQUEST=False,

    # 불필요하게 큰 요청 본문 제한
    MAX_CONTENT_LENGTH=4096
)


# ==========================================
# 5. HTTP 응답 보안 설정
# ==========================================

@app.after_request
def disable_cache(response):

    # 브라우저 및 Proxy에 예약 정보 캐시 방지
    response.headers["Cache-Control"] = "no-store"

    response.headers[
        "X-Content-Type-Options"
    ] = "nosniff"

    return response


# ==========================================
# 6. 로그인 상태 검증
# ==========================================

def login_required(func):

    @wraps(func)
    def wrapped(*args, **kwargs):

        # 로그인하지 않은 사용자의 API 접근 차단
        if session.get("staff") != STAFF_USERNAME:

            return jsonify(
                success=False,
                message="로그인이 필요합니다."
            ), 401

        return func(*args, **kwargs)

    return wrapped


# ==========================================
# 7. JSON 요청 검증
# ==========================================

def json_body():

    data = request.get_json(silent=True)

    # JSON Object 형식만 허용
    return data if isinstance(data, dict) else None


# ==========================================
# 8. UTC -> KST 시간 변환
# ==========================================

def to_kst(value):

    if value is None:
        return None

    # 기존 DB는 UTC 기준으로 시간을 저장
    if value.tzinfo is None:
        value = value.replace(tzinfo=timezone.utc)

    return value.astimezone(KST).isoformat(
        timespec="seconds"
    )


# ==========================================
# 9. 승객 개인정보 마스킹
# ==========================================

def mask_name(family, given):

    name = family + given

    if len(name) <= 1:
        return "*" * len(name)

    if len(name) == 2:
        return name[0] + "*"

    # 예시: 김하늘 -> 김*늘
    return (
        name[0]
        + "*" * (len(name) - 2)
        + name[-1]
    )


# ==========================================
# 10. 복제 데이터 최신성 상태 반환
# ==========================================

def heartbeat_payload(row):

    # Heartbeat 데이터가 없을 경우
    if row is None:
        return dict(
            status="UNKNOWN",
            source_at_kst=None,
            age_seconds=None
        )

    age = row["age_seconds"]

    # 시간 오류 또는 최신성 확인 불가
    if age is None or age < 0:
        status = "UNKNOWN"

    # 기준 시간 초과
    elif age > STALE_SECONDS:
        status = "STALE"

    # 최근 Heartbeat 확인
    else:
        status = "RECENT"

    return dict(
        status=status,
        stream_id=row["stream_id"],
        sequence_no=row["sequence_no"],
        source_at_kst=to_kst(
            row["source_at_utc"]
        ),
        age_seconds=age
    )


# ==========================================
# 11. DB 및 파일 접근 오류 처리
# ==========================================

@app.errorhandler(MySQLError)
@app.errorhandler(OSError)
def database_error(error):

    # 내부 DB 정보와 비밀번호는 사용자에게 노출하지 않음
    app.logger.warning(
        "Backend access failed: %s",
        type(error).__name__
    )

    return jsonify(
        success=False,
        message="현재 조회 서비스를 이용할 수 없습니다."
    ), 503


# ==========================================
# 12. 직원 로그인 API
# ==========================================

@app.post("/api/login")
def login():

    data = json_body()

    if data is None:
        return jsonify(
            success=False,
            message="JSON 요청이 필요합니다."
        ), 400

    username = data.get("username")
    password = data.get("password")

    # 입력값 형식 및 비밀번호 길이 검증
    if (
        not isinstance(username, str)
        or not isinstance(password, str)
        or len(password) > 256
    ):
        return jsonify(
            success=False,
            message="잘못된 로그인 요청입니다."
        ), 400

    # 저장된 비밀번호 해시와 입력값 비교
    password_ok = check_password_hash(
        STAFF_HASH,
        password
    )

    # 인증 실패 처리
    if username != STAFF_USERNAME or not password_ok:

        return jsonify(
            success=False,
            message="아이디 또는 비밀번호가 올바르지 않습니다."
        ), 401

    # 기존 세션 제거 및 로그인 상태 저장
    session.clear()

    session.permanent = True
    session["staff"] = STAFF_USERNAME

    return jsonify(
        success=True,
        username=STAFF_USERNAME
    )


# ==========================================
# 13. 로그인 세션 확인 API
# ==========================================

@app.get("/api/session")
@login_required
def session_status():

    return jsonify(
        success=True,
        username=session["staff"]
    )


# ==========================================
# 14. 직원 로그아웃 API
# ==========================================

@app.post("/api/logout")
def logout():

    # JSON 요청만 허용
    if json_body() is None:

        return jsonify(
            success=False,
            message="JSON 요청이 필요합니다."
        ), 400

    # 브라우저 로그인 세션 제거
    session.clear()

    return jsonify(
        success=True,
        message="로그아웃되었습니다."
    )


# ==========================================
# 15. 예약번호(PNR) 기반 조회 API
# ==========================================

@app.post("/api/reservations")
@login_required
def reservation():

    data = json_body()

    pnr = (
        data.get("pnr")
        if data is not None
        else None
    )

    # 예약번호는 영문 및 숫자 6자리만 허용
    if (
        not isinstance(pnr, str)
        or not re.fullmatch(
            r"[A-Z0-9]{6}",
            pnr.strip().upper(),
            flags=re.ASCII
        )
    ):
        return jsonify(
            success=False,
            message="영문/숫자 6자리 예약번호를 입력하세요."
        ), 400

    pnr = pnr.strip().upper()

    # db.py를 통해 실제 MySQL 데이터 조회
    rows, heartbeat = db.get_reservation(pnr)

    freshness = heartbeat_payload(heartbeat)

    notice = (
        "복제 신호 이후의 예약·변경 사항은 "
        "반영되지 않았을 수 있습니다."
    )

    # 일치하는 예약이 없을 경우
    if not rows:

        return jsonify(
            success=True,
            found=False,
            message="조회된 예약이 없습니다",
            notice="기준 시각 이후 접수 가능, 추가 확인 필요",
            heartbeat=freshness
        )

    # 여러 승객 및 왕복 여정을 처리할 수 있도록
    # 리스트 형태로 예약 상세 정보 반환
    items = []

    for row in rows:

        items.append(dict(

            passenger_ref=row["passenger_ref"],

            # 승객 이름 마스킹
            passenger_name=mask_name(
                row["family_name"],
                row["given_name"]
            ),

            # 좌석 및 운임 정보
            seat_no=row["seat_no"],
            booked_fare_krw=row["booked_fare_krw"],

            # 구간별 예약 및 취소 상태
            leg_status=row["leg_status"],
            cancelled=(
                row["leg_status"] == "CANCELLED"
            ),

            # 항공편 정보
            flight_no=row["flight_no"],
            origin_code=row["origin_code"],
            destination_code=row["destination_code"],

            # UTC를 한국 시각으로 변환
            departure_at_kst=to_kst(
                row["departure_at_utc"]
            ),

            arrival_at_kst=to_kst(
                row["arrival_at_utc"]
            ),

            flight_status=row["flight_status"]
        ))

    # WEB 컨테이너에 JSON 형식으로 전달
    return jsonify(
        success=True,
        found=True,
        pnr=rows[0]["pnr"],
        reservation_status=rows[0][
            "reservation_status"
        ],
        version=rows[0]["version"],
        items=items,
        heartbeat=freshness,
        notice=notice
    )


# ==========================================
# 16. 복제 데이터 최신성 조회 API
# ==========================================

@app.get("/api/replication/status")
@login_required
def replication_status():

    return jsonify(
        success=True,
        heartbeat=heartbeat_payload(
            db.get_heartbeat()
        )
    )


# ==========================================
# 17. WAS 및 DB Health Check
# ==========================================

@app.get("/health")
def health():

    # AWS 연결 여부는 점검하지 않음
    # 로컬 MySQL 조회 가능 여부만 확인
    db.check_db()

    return jsonify(
        status="ok",
        database="ok"
    )


# ==========================================
# Flask 개발 서버는 사용하지 않음
# Gunicorn에서 app:app 형태로 실행
# ==========================================
