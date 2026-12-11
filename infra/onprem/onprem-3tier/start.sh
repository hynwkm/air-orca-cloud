#!/usr/bin/env bash
# Air Orca | 온프레미스 DB → WAS → WEB 순차 실행
set -Eeuo pipefail
umask 077
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# 실제 저장소 구조: infra/onprem/onprem-3tier/onprem-{db,was,web}
# ROOT는 start.sh 위치이므로 Git clone 경로나 VM 배치 경로에 무관하다.
DB_DIR="$ROOT/onprem-db"
WAS_DIR="$ROOT/onprem-was"
WEB_DIR="$ROOT/onprem-web"
RAID=/srv/mysql-data
WAS_IMAGE=airorca-was:1.0
WEB_URL="${WEB_URL:-http://staff.air-orca.internal}"
WEB_IP="${WEB_IP:-172.16.10.100}"
PREPARE=0
STAGE=preflight
TEMP_FILE=''
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
fail() {
	log "ERROR: $*" >&2
	exit 1
}
cleanup() { if [[ -n "$TEMP_FILE" ]]; then rm -f -- "$TEMP_FILE"; fi; }
trap cleanup EXIT
# 오류 발생 시 실행 단계, 줄 번호, 종료 코드 출력.
on_error() {
	local rc="$1"
	local line="$2"
	log "ERROR: 단계=$STAGE, 줄=$line, 종료코드=$rc" >&2
	exit "$rc"
}
trap 'on_error "$?" "$LINENO"' ERR

# --prepare: 최초 이미지 다운로드/빌드가 필요한 경우에만 사용.
# 기본 실행은 로컬 이미지만 사용하므로 AWS/인터넷 단절에도 대응 가능.
case "${1:-}" in
'') ;;
--prepare) PREPARE=1 ;;
*) fail "사용법: $0 [--prepare]" ;;
esac
[[ $# -le 1 ]] || fail '인자가 너무 많습니다.'
[[ $EUID -eq 0 ]] || fail 'sudo bash start.sh 로 실행하세요.'
cd "$ROOT"

# 동일 스크립트의 동시 실행 방지 (별도 수동 Compose 명령까지 막지는 않음).
for cmd in docker mountpoint findmnt flock curl setfacl timeout; do
	command -v "$cmd" >/dev/null || fail "필수 명령 누락: $cmd"
done
exec 9>/run/lock/airorca-start.lock
flock -n 9 || fail '다른 start.sh가 실행 중입니다.'

# RAID 미마운트 시 OS 디스크에 신규 DB가 생성되는 상황 방지.
mountpoint -q "$RAID" || fail "$RAID 마운트 필요"
findmnt -n -o SOURCE,FSTYPE,TARGET --mountpoint "$RAID"
docker info >/dev/null || fail 'Docker Engine을 먼저 실행하세요.'
docker compose version
compose_help=$(docker compose up --help)
[[ "$compose_help" == *--wait-timeout* ]] || fail 'Compose --wait-timeout 지원 버전 필요'

# 각 Compose의 .env와 상대 경로를 해당 디렉터리 기준으로 해석.
# 논리적 서비스 이름(db/was/web)을 실제 디렉터리로 매핑한다.
tier_dir() {
	case "$1" in
	db) printf '%s\n' "$DB_DIR" ;;
	was) printf '%s\n' "$WAS_DIR" ;;
	web) printf '%s\n' "$WEB_DIR" ;;
	*) fail "알 수 없는 서비스: $1" ;;
	esac
}
dc() {
	local dir
	dir=$(tier_dir "$1")
	shift
	(cd "$dir" && docker compose -f compose.yml "$@")
}


# 필수 .env 파일이 없으면 .env.example에서 자동 생성 (기존 ./env 파일이 있으면 .env로 복사)
if [[ ! -f "$DB_DIR/.env" && -f "$DB_DIR/.env.example" ]]; then
	mv "$DB_DIR/.env.example" "$DB_DIR/.env"
	log "Created $DB_DIR/.env from .env.example"
fi
if [[ ! -f "$WAS_DIR/.env" && -f "$WAS_DIR/env" ]]; then
	mv "$WAS_DIR/env" "$WAS_DIR/.env"
	log "Copied $WAS_DIR/env to $WAS_DIR/.env"
elif [[ ! -f "$WAS_DIR/.env" && -f "$WAS_DIR/.env.example" ]]; then
	mv "$WAS_DIR/.env.example" "$WAS_DIR/.env"
	log "Created $WAS_DIR/.env from .env.example"
fi
[[ -f "$WAS_DIR/.env" ]] || fail "$WAS_DIR/.env 누락 (onprem-was/.env.example을 .env로 복사하세요)"

for tier in db was web; do
	dir=$(tier_dir "$tier")
	[[ -f "$dir/compose.yml" ]] || fail "$dir/compose.yml 누락"
	dc "$tier" config --quiet
done

# DB 초기화 스크립트 실행 권한 보장
[[ ! -f "$DB_DIR/mysql/init/01-create-user.sh" ]] || chmod +x "$DB_DIR/mysql/init/01-create-user.sh"

# DB Secrets 준비: 없으면 24자리 영문/숫자로 자동 생성, 예시/미초기화 상태의 형식 오류 파일은 재생성
install -d -m 700 "$DB_DIR/.secrets"
DB_PW_REGEX='^[a-zA-Z0-9_@#%+=.,:!-]{16,128}$'
for name in mysql_root db_auditor db_monitor web_reader; do
	sec_file="$DB_DIR/.secrets/${name}_password.txt"
	if [[ ! -s "$sec_file" ]]; then
		head -c 1024 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-24 >"$sec_file"
		log "Generated DB secret: ${name}_password.txt"
	else
		pw_val="$(tr -d '\r\n' <"$sec_file")"
		if [[ "$pw_val" =~ ^[[:space:]]*# || "$pw_val" == "test" || "$pw_val" == "monitor" ]]; then
			log "예시/플레이스홀더 DB secret(${name}_password.txt)을 감지하여 재생성합니다."
			head -c 1024 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-24 >"$sec_file"
		elif [[ ! "$pw_val" =~ $DB_PW_REGEX && ! -d "$RAID/mysql" ]]; then
			log "형식 미달 DB secret(${name}_password.txt)을 감지하여 재생성합니다."
			head -c 1024 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-24 >"$sec_file"
		fi
	fi
	pw_val="$(tr -d '\r\n' <"$sec_file")"
	[[ "$pw_val" =~ $DB_PW_REGEX ]] || fail "DB Secret 형식 오류(${name}_password.txt): 16~128자 영문/숫자/허용 특수문자만 사용 가능"
	chmod 644 "$sec_file"
done

STAGE=networks
# 방화벽(firewalld) 활성 시 직원용 웹 포트(http/80) 멱등적 허용
if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
	if ! firewall-cmd --quiet --query-service=http; then
		firewall-cmd --permanent --add-service=http >/dev/null
		firewall-cmd --reload >/dev/null
		log "Firewall OK: http(80/tcp)"
	fi
fi

# 외부 공유 네트워크: 없을 때만 생성, 기존 네트워크 재사용.
for net in db-network web-network; do
	if ! docker network inspect "$net" >/dev/null 2>&1; then
		docker network create --driver bridge "$net" >/dev/null
	fi
	[[ $(docker network inspect -f '{{.Driver}}' "$net") == bridge ]] || fail "$net: bridge 네트워크 아님"
	log "Network OK: $net"
done

STAGE=images
if ((PREPARE)); then
	dc db pull
	docker build -t "$WAS_IMAGE" "$WAS_DIR"
	dc web pull
else
	# 최초 실행 시 누락된 이미지가 있으면 --prepare 없이도 자동으로 pull/build 수행
	for tier in db was web; do
		images=$(dc "$tier" config --images)
		[[ -n "$images" ]] || fail "$tier 이미지 설정 누락"
		missing=0
		while IFS= read -r img; do
			if [[ -n "$img" ]] && ! docker image inspect "$img" >/dev/null 2>&1; then
				missing=1
				break
			fi
		done <<<"$images"
		if ((missing)); then
			log "$tier 누락 이미지 자동 준비 중..."
			if [[ "$tier" == "was" ]]; then
				docker build -t "$WAS_IMAGE" "$WAS_DIR"
			else
				dc "$tier" pull
			fi
		fi
	done
fi
# 서비스 구동 전에 필요한 이미지가 모두 로컬에 존재하는지 최종 점검.
for tier in db was web; do
	images=$(dc "$tier" config --images)
	[[ -n "$images" ]] || fail "$tier 이미지 설정 누락"
	while IFS= read -r img; do
		[[ -z "$img" ]] || docker image inspect "$img" >/dev/null || fail "이미지 누락: $img"
	done <<<"$images"
done
docker image inspect "$WAS_IMAGE" >/dev/null || fail "$WAS_IMAGE 누락"

STAGE=secrets
# WAS는 UID/GID 10001 사용. 기존 해시/세션 키를 유지하되 길이 미달 시 재생성한다.
SECRET_DIR="$WAS_DIR/.secrets"
install -d -m 700 "$SECRET_DIR"
# 신규 직원 비밀번호는 터미널에서 입력 (시연 계정이면 기존 지정값 입력).
# 평문을 스크립트나 Docker 명령 인수에 저장하지 않는다.
make_secret() {
	local path=$1 code=$2
	shift 2
	[[ ! -e "$path" || -s "$path" ]] || fail "빈 Secret 파일: $path"
	[[ ! -L "$path" ]] || fail "Secret 심볼릭 링크 금지: $path"
	if [[ ! -e "$path" ]]; then
		TEMP_FILE=$(mktemp "$SECRET_DIR/.secret.XXXXXX")
		docker run --rm -i --pull never --network none --entrypoint python "$WAS_IMAGE" -c "$code" "$@" >"$TEMP_FILE"
		[[ -s "$TEMP_FILE" ]] || fail "Secret 생성 실패: $path"
		chown root:10001 "$TEMP_FILE"
		chmod 640 "$TEMP_FILE"
		mv -- "$TEMP_FILE" "$path"
		TEMP_FILE=''
	fi
	chown root:10001 "$path"
	chmod 640 "$path"
}
WAS_SECRET_CHANGED=0
HASH="$SECRET_DIR/staff_password_hash.txt"
if [[ -e "$HASH" ]] && grep -qE '^[[:space:]]*#' "$HASH"; then
	log "예시 주석 파일($HASH)을 감지하여 새로 생성합니다."
	rm -f -- "$HASH"
fi
if [[ ! -e "$HASH" ]]; then
	[[ -t 0 ]] || fail '최초 직원 비밀번호 생성은 대화형 터미널에서 실행하세요.'
	while true; do
		read -rs -p '직원 계정 비밀번호 입력(영문/숫자): ' STAFF_PASSWORD
		echo
		if [[ "$STAFF_PASSWORD" =~ ^[a-zA-Z0-9]+$ ]]; then
			break
		fi
		log "ERROR: 비밀번호는 영문과 숫자만 사용할 수 있습니다."
	done

    make_secret "$HASH" 'import sys; from werkzeug.security import generate_password_hash; print(generate_password_hash(sys.stdin.read().rstrip("\n")))' <<<"$STAFF_PASSWORD"
    unset STAFF_PASSWORD
    WAS_SECRET_CHANGED=1
else
	make_secret "$HASH" ''
fi
SESSION_KEY_FILE="$SECRET_DIR/session_secret_key.txt"
if [[ -e "$SESSION_KEY_FILE" ]]; then
	session_char_len="$(tr -d '[:space:]' <"$SESSION_KEY_FILE" | wc -m)"
	if grep -qE '^[[:space:]]*#' "$SESSION_KEY_FILE" || [[ "$session_char_len" -lt 32 ]]; then
		log "기존 session_secret_key.txt가 예시 주석이거나 32자 미만이라 재생성합니다."
		rm -f -- "$SESSION_KEY_FILE"
		WAS_SECRET_CHANGED=1
	fi
fi
if [[ ! -e "$SESSION_KEY_FILE" ]]; then
	WAS_SECRET_CHANGED=1
fi
make_secret "$SESSION_KEY_FILE" 'import secrets; print(secrets.token_hex(32))'
# 공유 DB Secret은 MySQL 소유권을 유지하고 WAS 사용자 읽기 ACL만 추가.
setfacl -m u:10001:r "$DB_DIR/.secrets/web_reader_password.txt"
# SELinux 활성 환경: 공유 가능한 container_file_t 라벨 적용.
if command -v getenforce >/dev/null && [[ $(getenforce) != Disabled ]]; then
	command -v semanage >/dev/null || fail 'policycoreutils-python-utils 설치 필요'
	command -v restorecon >/dev/null || fail 'restorecon 명령 필요'
	for dir in "$DB_DIR/.secrets" "$SECRET_DIR"; do
		# 실제 Secret 디렉터리의 절대 경로를 기준으로 fcontext 규칙 설정.
		rule="$dir(/.*)?"
		semanage fcontext -a -t container_file_t "$rule" 2>/dev/null || semanage fcontext -m -t container_file_t "$rule"
		restorecon -R "$dir"
	done
fi
# 실제 WAS 사용자로 Secret 마운트와 접근 가능 여부 확인.
# 변수는 WAS 컨테이너 내부에서 해석한다.
# shellcheck disable=SC2016
dc was run --rm --no-deps --pull never --entrypoint sh was -ec '
  for f in web_reader_password staff_password_hash session_secret_key; do
    test -r "/run/secrets/$f" && test -s "/run/secrets/$f" || { echo "Secret access failed: $f" >&2; exit 1; }
  done'

# 서비스 기동 실패 시 현재 단계 로그를 남기고 이후 단계 중단.
start_tier() {
	local tier=$1 seconds=$2
	local extra_flags=()
	if [[ "$tier" == "was" && "$WAS_SECRET_CHANGED" -eq 1 ]]; then
		extra_flags+=(--force-recreate)
	fi
	STAGE=$tier
	log "Starting $tier ..."
	if ! dc "$tier" up -d --no-build --pull never --wait --wait-timeout "$seconds" "${extra_flags[@]}"; then
		dc "$tier" ps -a || true
		fail "$tier 실행 실패: cd $(tier_dir "$tier"); docker compose logs --tail 100"
	fi
}
# DB → 실제 TCP 인증 및 6개 테이블 조회 검증 (빈 테이블도 허용).
start_tier db 300
STAGE=db-readiness
# 환경변수 및 Secret은 DB 컨테이너 내부에서 해석한다.
# shellcheck disable=SC2016
timeout 30s docker exec -i mysql-replica sh -se <<'SH'
MYSQL_PWD="$(cat /run/secrets/mysql_root_password)" mysql -uroot --connect-timeout=5 -D "$MYSQL_DATABASE" -e "GRANT PROCESS, REPLICATION CLIENT ON *.* TO 'db_monitor'@'%';" >/dev/null
has_hb=$(MYSQL_PWD="$(cat /run/secrets/mysql_root_password)" mysql -uroot --connect-timeout=5 -D "$MYSQL_DATABASE" -Nse "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE() AND table_name = 'replication_heartbeat';")
if [ "$has_hb" = "1" ]; then
  MYSQL_PWD="$(cat /run/secrets/mysql_root_password)" mysql -uroot --connect-timeout=5 -D "$MYSQL_DATABASE" -e "GRANT SELECT ON replication_heartbeat TO 'db_monitor'@'%';" >/dev/null
fi
SH
# 환경변수 및 Secret은 DB 컨테이너 내부에서 해석한다.
# shellcheck disable=SC2016
timeout 30s docker exec mysql-replica sh -ec '
  MYSQL_PWD="$(cat /run/secrets/web_reader_password)" mysql --protocol=TCP -h 127.0.0.1 -uweb_reader --connect-timeout=5 -D "$MYSQL_DATABASE" -N -e "SELECT 1 FROM flight LIMIT 1; SELECT 1 FROM flight_seat LIMIT 1; SELECT 1 FROM reservation LIMIT 1; SELECT 1 FROM reservation_item LIMIT 1; SELECT 1 FROM operation_log LIMIT 1; SELECT 1 FROM replication_heartbeat LIMIT 1;" >/dev/null'
log 'DB SQL readiness OK'

# WAS → 실제 로컬 DB에 접속하는 /health API가 정상이어야 WEB 실행.
start_tier was 180
STAGE=was-readiness
timeout 20s docker exec airorca-was python -c 'import json,urllib.request; r=json.load(urllib.request.urlopen("http://127.0.0.1:8000/health",timeout=10)); assert r.get("status")=="ok" and r.get("database")=="ok"'
log 'WAS /health OK'

# WEB → 실제 HTTP 및 Reverse Proxy 경로 확인.
# /api/session은 미인증 호출 시 WAS가 401 JSON을 반환해야 정상.
start_tier web 120
STAGE=web-readiness
curl --noproxy '*' --resolve "staff.air-orca.internal:80:${WEB_IP}" -fsS --max-time 10 "${WEB_URL%/}/" >/dev/null
status=$(curl --noproxy '*' --resolve "staff.air-orca.internal:80:${WEB_IP}" -sS --max-time 10 -o /dev/null -w '%{http_code}' "${WEB_URL%/}/api/session")
[[ "$status" == 401 ]] || fail "WEB → WAS /api/session HTTP $status (기대: 401)"
ip_status=$(curl --noproxy '*' -sS --max-time 10 -o /dev/null -w '%{http_code}' "http://${WEB_IP}/")
[[ "$ip_status" == 403 ]] || fail "IP 직접 접속 차단 실패: http://${WEB_IP}/ HTTP $ip_status (기대: 403)"
log 'WEB HTTP / Reverse Proxy OK'


STAGE=summary
for tier in db was web; do dc "$tier" ps; done

# 모든 서비스 정상 실행 후 예시 파일 삭제
STAGE=cleanup-examples

for dir in "$DB_DIR" "$WAS_DIR"; do

    # 환경변수 예시 파일 삭제
    if [[ -f "$dir/.env.example" ]]; then
        rm -f -- "$dir/.env.example"
        log "Removed: $dir/.env.example"
    fi

    # Secrets 예시 디렉터리 삭제 (.secrets.example 및 구 secrets.example 모두 대응)
    for sec_ex in "$dir/.secrets.example" "$dir/secrets.example"; do
        if [[ -d "$sec_ex" ]]; then
            rm -rf -- "$sec_ex"
            log "Removed: $sec_ex"
        fi
    done

done

log "Example cleanup completed"

STAGE=complete
log "All services ready: $WEB_URL (도메인: http://staff.air-orca.internal)"

# 복제 상태 및 데이터 최신성은 별도 검증 대상이며 기동 조건이 아니다.
