#!/bin/bash
set -Eeuo pipefail

# ==========================================
# Air Orca - MySQL User Initialization
# ==========================================

# 1. Docker Secrets에서 비밀번호 읽기
ROOT_PASSWORD="$(cat /run/secrets/mysql_root_password)"
AUDITOR_PASSWORD="$(cat /run/secrets/db_auditor_password)"
WEB_PASSWORD="$(cat /run/secrets/web_reader_password)"
MONITOR_PASSWORD="$(cat /run/secrets/db_monitor_password)"

DATABASE_NAME="${MYSQL_DATABASE:?MYSQL_DATABASE is not set}"

# 2. DB 이름 검증 (프로젝트 규칙: 영문 시작, 영문/숫자 최대 64자)
# GRANT에서 와일드카드로 해석될 수 있는 _ 및 % 제외
if [[ ! "$DATABASE_NAME" =~ ^[a-zA-Z][a-zA-Z0-9]{0,63}$ ]]; then
	echo "[ERROR] Invalid database name."
	exit 1
fi

# 3. 비밀번호 검증
# 작은따옴표, 역슬래시, 공백, 줄바꿈 등은 허용하지 않음
PASSWORD_REGEX='^[a-zA-Z0-9_@#%+=.,:!-]{16,128}$'

for PASSWORD in "$ROOT_PASSWORD" "$AUDITOR_PASSWORD" "$WEB_PASSWORD" "$MONITOR_PASSWORD"; do
	if [[ ! "$PASSWORD" =~ $PASSWORD_REGEX ]]; then
		echo "[ERROR] Password format is invalid."
		echo "[ERROR] Use 16-128 characters from the allowed set."
		exit 1
	fi
done

# 4. 임시 MySQL 인증 설정 파일 생성
MYSQL_CNF="$(mktemp)"
chmod 600 "$MYSQL_CNF"

cleanup() {
	rm -f "$MYSQL_CNF"
}
trap cleanup EXIT

# 5. MySQL root 인증 정보 저장
cat >"$MYSQL_CNF" <<EOF
[client]
user=root
password="${ROOT_PASSWORD}"
EOF

# 6. DB 사용자 및 권한 생성
mysql --defaults-extra-file="$MYSQL_CNF" <<SQL

-- DB 모니터링 계정
CREATE USER IF NOT EXISTS 'db_auditor'@'%'
IDENTIFIED BY '${AUDITOR_PASSWORD}';
ALTER USER 'db_auditor'@'%'
IDENTIFIED BY '${AUDITOR_PASSWORD}';

GRANT SELECT, SHOW VIEW
ON \`${DATABASE_NAME}\`.*
TO 'db_auditor'@'%';

-- 복제 상태 조회 전용 권한 (SHOW REPLICA STATUS)
GRANT REPLICATION CLIENT ON *.*
TO 'db_auditor'@'%';


-- WAS 조회 전용 계정
CREATE USER IF NOT EXISTS 'web_reader'@'%'
IDENTIFIED BY '${WEB_PASSWORD}';
ALTER USER 'web_reader'@'%'
IDENTIFIED BY '${WEB_PASSWORD}';

GRANT SELECT
ON \`${DATABASE_NAME}\`.*
TO 'web_reader'@'%';


-- 모니터링 전용 계정 (Exporter + Grafana replication_heartbeat 조회)
CREATE USER IF NOT EXISTS 'db_monitor'@'%'
IDENTIFIED BY '${MONITOR_PASSWORD}';
ALTER USER 'db_monitor'@'%'
IDENTIFIED BY '${MONITOR_PASSWORD}';

GRANT PROCESS, REPLICATION CLIENT
ON *.*
TO 'db_monitor'@'%';

GRANT SELECT
ON \`${DATABASE_NAME}\`.replication_heartbeat
TO 'db_monitor'@'%';

SQL

echo "[OK] DB 사용자 및 권한 설정 완료"

# source 방식으로 실행되더라도 상위 docker-entrypoint.sh에 셸 옵션/trap이 남지 않도록 복원
trap - EXIT
set +Eeuo pipefail
