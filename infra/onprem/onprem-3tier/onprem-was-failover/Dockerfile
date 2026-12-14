# WAS-커스텀 이미지->Python, 라이브러리 설치, Gunicorn 실행 환경


# Python 공식 경량 이미지 사용
FROM python:3.12-slim

# Python 실행 환경 설정
# pyc 캐시 파일 생성 방지
# 로그 버퍼링 없이 표준 출력으로 전달
# HOME=/tmp: --no-create-home 계정(airorca)에서 Gunicorn control socket 생성 권한 오류 방지
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    HOME=/tmp

# 컨테이너 내부 작업 디렉터리 설정
WORKDIR /app

# Python 공식 slim 이미지에 포함된 공인 CA 저장소를 RDS Proxy 인증서 검증에 사용
RUN test -s /etc/ssl/certs/ca-certificates.crt

# Python 라이브러리 파일 복사

COPY requirements.txt .

# WAS 실행에 필요한 라이브러리 설치

RUN pip install --no-cache-dir -r requirements.txt

# WAS 전용 실행 사용자 및 그룹 생성
# root 권한으로 애플리케이션 실행 방지
RUN groupadd --gid 10001 airorca && \
    useradd --uid 10001 \
            --gid 10001 \
            --no-create-home \
            --shell /usr/sbin/nologin \
            airorca

# WAS 애플리케이션 소스 복사
# app.py, db.py를 컨테이너 내부 /app에 배치
COPY app/ .

# Non-root 사용자로 실행-> UID,GID로 지정
USER 10001:10001

# WAS 내부 서비스 포트 명시
# WEB서버 접근 포트

EXPOSE 8000

# Gunicorn 기반 Flask WAS 실행
# APP_HOST, APP_PORT는 Compose에서 환경변수로 전달
# Worker 2개를 사용하여 HTTP 요청 처리 
# 로그는 Docker 표준 출력 및 표준 오류로 전달
# exec를 사용하여 Gunicorn이 종료 신호를 직접 수신

CMD ["sh", "-c", "exec gunicorn --bind ${APP_HOST:-0.0.0.0}:${APP_PORT:-8000} --workers 2 --timeout 30 --access-logfile - --error-logfile - app:app"]
