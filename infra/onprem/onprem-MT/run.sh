#!/usr/bin/env bash
set -euo pipefail

# ==============================================================================
# Air Orca 온프레미스 통합 모니터링 스택 실행 및 관리 스크립트
# 위치: air-orca-cloud-onprem-monitoring/run.sh
# ==============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

ENV_FILE="$SCRIPT_DIR/.env"
ENV_EXAMPLE="$SCRIPT_DIR/.env.example"
CERT_SCRIPT="$SCRIPT_DIR/scripts/gen-self-signed-cert.sh"
CERT_FILE="$SCRIPT_DIR/nginx/certs/grafana.crt"
KEY_FILE="$SCRIPT_DIR/nginx/certs/grafana.key"
HEARTBEAT_PID_FILE="/tmp/air-orca-replication-heartbeat.pid"
HEARTBEAT_LOG_FILE="/tmp/air-orca-replication-heartbeat.log"

# 색상 정의 (터미널 출력용)
if [[ -t 1 ]]; then
	RED='\033[0;31m'
	GREEN='\033[0;32m'
	YELLOW='\033[1;33m'
	BLUE='\033[0;34m'
	BOLD='\033[1m'
	NC='\033[0m'
else
	RED='' GREEN='' YELLOW='' BLUE='' BOLD='' NC=''
fi

info() { echo -e "${BLUE}[INFO]${NC} $*"; }
success() { echo -e "${GREEN}[OK]${NC} $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }

# Docker Compose 명령어 감지 (v2 `docker compose` 우선, v1 `docker-compose` 폴백)
detect_compose() {
	if docker compose version >/dev/null 2>&1; then
		COMPOSE_CMD=(docker compose)
	elif command -v docker-compose >/dev/null 2>&1; then
		COMPOSE_CMD=(docker-compose)
	else
		error "Docker Compose가 설치되어 있지 않습니다."
		exit 1
	fi
}

# .env 파일에서 특정 키 값 읽기 (따옴표 제거)
get_env_val() {
	local key="$1"
	local default_val="${2:-}"
	if [[ ! -f "$ENV_FILE" ]]; then
		echo "$default_val"
		return
	fi
	local val
	val="$(grep -E "^${key}=" "$ENV_FILE" | tail -n 1 | cut -d'=' -f2- || true)"
	val="${val%\"}"
	val="${val#\"}"
	val="${val%\'}"
	val="${val#\'}"
	if [[ -z "$val" ]]; then
		echo "$default_val"
	else
		echo "$val"
	fi
}

# .env 파일에 키 추가 또는 업데이트
set_env_val() {
	local key="$1"
	local val="$2"
	if grep -qE "^${key}=" "$ENV_FILE"; then
		local tmp_file
		tmp_file="$(mktemp)"
		awk -v k="$key" -v v="$val" '
      BEGIN { FS="="; OFS="=" }
      $1 == k { print k, v; next }
      { print }
    ' "$ENV_FILE" >"$tmp_file"
		mv "$tmp_file" "$ENV_FILE"
	else
		printf "\n%s=%s\n" "$key" "$val" >>"$ENV_FILE"
	fi
	chmod 600 "$ENV_FILE"
}

# 3-Tier DB Secret(../onprem-3tier/onprem-db/.secrets/db_monitor_password.txt)에서 계정/비밀번호 자동 동기화
sync_db_monitor_password() {
	local secret_file="$SCRIPT_DIR/../onprem-3tier/onprem-db/.secrets/db_monitor_password.txt"
	if [[ -s "$secret_file" ]]; then
		local current_user
		current_user="$(get_env_val MONITORING_DB_USER "")"
		if [[ -z "$current_user" || "$current_user" == "db_auditor" ]]; then
			set_env_val "MONITORING_DB_USER" "db_monitor"
		fi
		local secret_pw
		secret_pw="$(tr -d '\r\n' <"$secret_file")"
		if [[ -n "$secret_pw" ]]; then
			local current_pw
			current_pw="$(get_env_val MONITORING_DB_PASSWORD "")"
			if [[ "$current_pw" != "$secret_pw" ]]; then
				set_env_val "MONITORING_DB_PASSWORD" "'${secret_pw}'"
				success "3-Tier DB Secret에서 MONITORING_DB_PASSWORD를 자동으로 동기화했습니다."
			fi
		fi
	fi
}

# AWS CLI 자격 증명을 .env(AWS_GRAFANA_ROLE_ARN, AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, AWS_SESSION_TOKEN)에 자동 반영
sync_aws_credentials() {
	if ! command -v aws >/dev/null 2>&1; then
		warn "aws CLI를 찾을 수 없어 AWS CloudWatch 자격 증명 자동 설정을 건너뜁니다."
		return 0
	fi

	local role_arn="${AWS_GRAFANA_ROLE_ARN:-$(get_env_val AWS_GRAFANA_ROLE_ARN "")}"
	local key_id="" secret_key="" session_token=""

	if [[ -n "$role_arn" ]]; then
		local creds=""
		if creds="$(aws sts assume-role \
			--role-arn "$role_arn" \
			--role-session-name "air-orca-grafana" \
			--query 'Credentials.[AccessKeyId,SecretAccessKey,SessionToken]' \
			--output text 2>/dev/null)"; then
			read -r key_id secret_key session_token <<<"$creds"
		else
			warn "AWS_GRAFANA_ROLE_ARN(${role_arn}) AssumeRole에 실패했습니다. 기본 자격 증명을 확인합니다."
		fi
	fi

	if [[ -z "$key_id" || -z "$secret_key" ]]; then
		local exported=""
		if exported="$(aws configure export-credentials --format env-no-export 2>/dev/null)"; then
			key_id="$(awk -F= '$1=="AWS_ACCESS_KEY_ID"{print substr($0, index($0,$2))}' <<<"$exported" | tail -n 1)"
			secret_key="$(awk -F= '$1=="AWS_SECRET_ACCESS_KEY"{print substr($0, index($0,$2))}' <<<"$exported" | tail -n 1)"
			session_token="$(awk -F= '$1=="AWS_SESSION_TOKEN"{print substr($0, index($0,$2))}' <<<"$exported" | tail -n 1)"
		fi
	fi

	if [[ -z "$key_id" || -z "$secret_key" ]]; then
		key_id="$(aws configure get aws_access_key_id 2>/dev/null || true)"
		secret_key="$(aws configure get aws_secret_access_key 2>/dev/null || true)"
		session_token="$(aws configure get aws_session_token 2>/dev/null || true)"
	fi

	if [[ -n "$key_id" && -n "$secret_key" ]]; then
		set_env_val "AWS_GRAFANA_ROLE_ARN" "$role_arn"
		set_env_val "AWS_ACCESS_KEY_ID" "$key_id"
		set_env_val "AWS_SECRET_ACCESS_KEY" "$secret_key"
		set_env_val "AWS_SESSION_TOKEN" "$session_token"
		success "AWS CloudWatch 자격 증명을 .env에 자동으로 동기화했습니다."
	else
		warn "AWS CLI 자격 증명이 없어 AWS CloudWatch 환경변수는 비워둡니다."
	fi
}

# Aurora 원본 replication_heartbeat(aurora-to-onprem) 5초 주기 자동 갱신 루프 시작
start_replication_heartbeat() {
	if [[ -f "$HEARTBEAT_PID_FILE" ]]; then
		local existing_pid
		existing_pid="$(cat "$HEARTBEAT_PID_FILE" 2>/dev/null || true)"
		if [[ -n "$existing_pid" ]] && kill -0 "$existing_pid" 2>/dev/null; then
			success "복제 하트비트(aurora-to-onprem)가 이미 실행 중입니다 (PID: ${existing_pid})."
			return 0
		fi
		rm -f "$HEARTBEAT_PID_FILE"
	fi

	if ! docker ps --format '{{.Names}}' | grep -qx "mysql-replica"; then
		warn "mysql-replica 컨테이너가 실행 중이 아니어서 복제 하트비트 자동 시작을 건너뜁니다."
		return 0
	fi

	if ! command -v aws >/dev/null 2>&1; then
		warn "aws CLI가 없어 복제 하트비트 자동 시작을 건너뜁니다."
		return 0
	fi

	local aws_dir="$SCRIPT_DIR/../../aws"
	local aurora_ep="${AURORA_WRITER_ENDPOINT:-}"
	if [[ -z "$aurora_ep" ]] && command -v terraform >/dev/null 2>&1 && [[ -d "$aws_dir" ]]; then
		aurora_ep="$(terraform -chdir="$aws_dir" output -raw aurora_writer_endpoint 2>/dev/null || true)"
	fi
	if [[ -z "$aurora_ep" || "$aurora_ep" == *"No outputs found"* ]]; then
		warn "Aurora Writer 엔드포인트를 확인할 수 없어 복제 하트비트 자동 시작을 건너뜁니다."
		return 0
	fi

	local secret_id secret_json admin_pw=""
	secret_id="$(aws secretsmanager list-secrets --query "SecretList[?starts_with(Name, 'air-orca/bootstrap-admin-')].Name | [0]" --output text 2>/dev/null || true)"
	if [[ -n "$secret_id" && "$secret_id" != "None" ]]; then
		secret_json="$(aws secretsmanager get-secret-value --secret-id "$secret_id" --query SecretString --output text 2>/dev/null || true)"
		if [[ -n "$secret_json" ]]; then
			if command -v python3 >/dev/null 2>&1; then
				admin_pw="$(python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])' <<<"$secret_json" 2>/dev/null || true)"
			elif command -v jq >/dev/null 2>&1; then
				admin_pw="$(jq -r '.password // empty' <<<"$secret_json" 2>/dev/null || true)"
			fi
		fi
	fi
	if [[ -z "$admin_pw" ]]; then
		warn "Aurora 관리자 비밀번호(bootstrap-admin)를 조회할 수 없어 복제 하트비트 자동 시작을 건너뜁니다."
		return 0
	fi

	# shellcheck disable=SC2016
	AURORA_EP="$aurora_ep" HEARTBEAT_MYSQL_PWD="$admin_pw" nohup bash -c '
		trap "exit 0" TERM INT
		while true; do
			docker exec -e MYSQL_PWD="$HEARTBEAT_MYSQL_PWD" mysql-replica \
				mysql -h "$AURORA_EP" -u orcaadmin --ssl-mode=REQUIRED -D airline \
				-e "INSERT INTO replication_heartbeat (stream_id, sequence_no, source_at_utc) VALUES ('\''aurora-to-onprem'\'', 1, UTC_TIMESTAMP(6)) ON DUPLICATE KEY UPDATE sequence_no = sequence_no + 1, source_at_utc = UTC_TIMESTAMP(6);" \
				>/dev/null 2>&1 || true
			sleep 5
		done
	' >"$HEARTBEAT_LOG_FILE" 2>&1 &
	local hb_pid=$!
	echo "$hb_pid" >"$HEARTBEAT_PID_FILE"
	success "복제 하트비트(aurora-to-onprem, 5초 주기)를 백그라운드에서 시작했습니다 (PID: ${hb_pid})."
}

# 백그라운드 복제 하트비트 루프 중지
stop_replication_heartbeat() {
	if [[ -f "$HEARTBEAT_PID_FILE" ]]; then
		local existing_pid
		existing_pid="$(cat "$HEARTBEAT_PID_FILE" 2>/dev/null || true)"
		if [[ -n "$existing_pid" ]] && kill -0 "$existing_pid" 2>/dev/null; then
			kill "$existing_pid" 2>/dev/null || true
			success "복제 하트비트(aurora-to-onprem)를 중지했습니다 (PID: ${existing_pid})."
		fi
		rm -f "$HEARTBEAT_PID_FILE"
	fi
}

# 1. 초기 환경 설정 (.env 생성 및 필수 변수 점검)
cmd_init() {
	info "환경 설정 파일(.env)을 점검합니다..."

	if [[ ! -f "$ENV_FILE" ]]; then
		if [[ ! -f "$ENV_EXAMPLE" ]]; then
			error ".env.example 파일을 찾을 수 없습니다."
			exit 1
		fi
		(umask 077 && cp "$ENV_EXAMPLE" "$ENV_FILE")
		chmod 600 "$ENV_FILE"
		success ".env.example을 복사하여 .env 파일을 생성했습니다 (권한 600)."
	else
		chmod 600 "$ENV_FILE"
		info "기존 .env 파일을 사용합니다."
	fi

	sync_db_monitor_password
	sync_aws_credentials

	local host_ip bind_ip admin_pw db_user db_pw db_addr db_name
	host_ip="$(get_env_val MONITORING_HOST_IP "172.16.10.100")"
	bind_ip="$(get_env_val NGINX_BIND_IP "0.0.0.0")"
	admin_pw="$(get_env_val GRAFANA_ADMIN_PASSWORD "")"
	db_addr="$(get_env_val MONITORING_DB_ADDRESS "mysql-replica:3306")"
	db_name="$(get_env_val MONITORING_DB_NAME "airline")"
	db_user="$(get_env_val MONITORING_DB_USER "db_monitor")"
	db_pw="$(get_env_val MONITORING_DB_PASSWORD "")"

	# 대화형 터미널일 경우 필수 항목 입력 유도
	if [[ -t 0 ]]; then
		read -rp "모니터링 VM IPv4 주소 [${host_ip}]: " input_ip
		if [[ -n "$input_ip" ]]; then
			set_env_val "MONITORING_HOST_IP" "$input_ip"
			local port
			port="$(get_env_val NGINX_HTTPS_PORT "8443")"
			set_env_val "GRAFANA_ROOT_URL" "https://${input_ip}:${port}"
		fi

		read -rp "Nginx 바인딩 IP (외부 관리망 접속 허용: 0.0.0.0) [${bind_ip}]: " input_bind_ip
		set_env_val "NGINX_BIND_IP" "${input_bind_ip:-$bind_ip}"

		if [[ -z "$admin_pw" || "$admin_pw" == "change-me-strong-password" ]]; then
			read -rsp "Grafana 관리자 비밀번호 (GRAFANA_ADMIN_PASSWORD): " input_admin_pw
			echo
			if [[ -n "$input_admin_pw" ]]; then
				set_env_val "GRAFANA_ADMIN_PASSWORD" "'${input_admin_pw}'"
			else
				warn "GRAFANA_ADMIN_PASSWORD가 기본값 또는 빈 값입니다. 기동 전 .env를 수정하세요."
			fi
		fi

		if [[ -z "$db_pw" ]]; then
			read -rp "MySQL 접속 주소 [${db_addr}]: " input_db_addr
			set_env_val "MONITORING_DB_ADDRESS" "${input_db_addr:-$db_addr}"

			read -rp "MySQL 스키마 이름 [${db_name}]: " input_db_name
			set_env_val "MONITORING_DB_NAME" "${input_db_name:-$db_name}"

			read -rp "MySQL 모니터링 계정 [${db_user}]: " input_db_user
			set_env_val "MONITORING_DB_USER" "${input_db_user:-$db_user}"

			read -rsp "MySQL 모니터링 계정 비밀번호 (MONITORING_DB_PASSWORD): " input_db_pw
			echo
			if [[ -n "$input_db_pw" ]]; then
				set_env_val "MONITORING_DB_PASSWORD" "'${input_db_pw}'"
			else
				warn "MONITORING_DB_PASSWORD가 비어 있습니다. 기동 전 .env에 반드시 입력해야 합니다."
			fi
		fi
	fi

	success "환경 설정 점검 완료. 필요 시 'vi .env'로 세부 값을 조정하세요."
}

# 2. TLS 인증서 생성/갱신
cmd_cert() {
	local target_ip="${1:-}"
	if [[ ! -x "$CERT_SCRIPT" ]]; then
		chmod +x "$CERT_SCRIPT"
	fi
	info "Nginx용 자체 서명 TLS 인증서를 생성합니다..."
	if [[ -n "$target_ip" ]]; then
		bash "$CERT_SCRIPT" "$target_ip"
	else
		bash "$CERT_SCRIPT"
	fi
	success "TLS 인증서 생성이 완료되었습니다."
}

# 사전 점검 (up 실행 전 호출)
preflight_check() {
	if ! command -v docker >/dev/null 2>&1; then
		error "docker 명령어를 찾을 수 없습니다."
		exit 1
	fi
	detect_compose

	# .env가 없으면 .env.example에서 자동 생성 (기존 .env는 유지해 멱등성 보장)
	if [[ ! -f "$ENV_FILE" ]]; then
		if [[ ! -f "$ENV_EXAMPLE" ]]; then
			error ".env 및 .env.example 파일이 없습니다."
			exit 1
		fi
		(umask 077 && cp "$ENV_EXAMPLE" "$ENV_FILE")
		chmod 600 "$ENV_FILE"
		success ".env.example을 복사하여 .env 파일을 자동 생성했습니다 (권한 600)."
	fi

	sync_db_monitor_password
	sync_aws_credentials

	local admin_pw db_pw db_net
	admin_pw="$(get_env_val GRAFANA_ADMIN_PASSWORD "")"
	db_pw="$(get_env_val MONITORING_DB_PASSWORD "")"
	db_net="$(get_env_val DB_DOCKER_NETWORK "db-network")"

	# 기본 비밀번호인 경우 SIGPIPE 없이 20자리 랜덤 비밀번호 자동 생성
	if [[ -z "$admin_pw" || "$admin_pw" == "change-me-strong-password" ]]; then
		admin_pw="$(head -c 1024 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-20)"
		set_env_val "GRAFANA_ADMIN_PASSWORD" "'${admin_pw}'"
		success "GRAFANA_ADMIN_PASSWORD가 기본값이라 자동 생성했습니다 (admin / ${admin_pw})."
	fi

	if [[ -z "$db_pw" ]]; then
		error ".env의 MONITORING_DB_PASSWORD가 설정되지 않았습니다."
		exit 1
	fi

	if ! docker network inspect "$db_net" >/dev/null 2>&1; then
		error "외부 Docker 네트워크 '${db_net}'가 존재하지 않습니다."
		echo "  -> 사내 DB Compose 스택을 먼저 기동하거나, 테스트 시 'docker network create ${db_net}'를 실행하세요."
		exit 1
	fi

	if [[ ! -f "$CERT_FILE" || ! -f "$KEY_FILE" ]]; then
		warn "TLS 인증서가 없어 자동 생성합니다..."
		cmd_cert
	fi

	info "docker-compose.yml 구문을 검증합니다..."
	"${COMPOSE_CMD[@]}" config --quiet
	success "사전 점검 통과"
}

# 3. 스택 시작
cmd_up() {
	preflight_check

	# 방화벽(firewalld) 활성 시 관리용 HTTPS 포트(기본 8443/tcp) 멱등적 허용
	local port
	port="$(get_env_val NGINX_HTTPS_PORT "8443")"
	if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
		if ! firewall-cmd --quiet --query-port="${port}/tcp"; then
			info "방화벽에 ${port}/tcp 포트를 허용합니다..."
			firewall-cmd --permanent --add-port="${port}/tcp" >/dev/null
			firewall-cmd --reload >/dev/null
		fi
	fi

	info "Air Orca 온프레미스 모니터링 스택(7개 컨테이너)을 시작합니다..."
	"${COMPOSE_CMD[@]}" up -d

	# 사용 완료된 예시 파일 삭제 (멱등성 보장)
	if [[ -f "$ENV_FILE" && -f "$ENV_EXAMPLE" ]]; then
		rm -f -- "$ENV_EXAMPLE"
		success "사용 완료된 .env.example 파일을 삭제했습니다."
	fi
	if [[ -f "$SCRIPT_DIR/mysqld-exporter/.my.cnf.example" ]]; then
		rm -f -- "$SCRIPT_DIR/mysqld-exporter/.my.cnf.example"
		success "사용 완료된 mysqld-exporter/.my.cnf.example 파일을 삭제했습니다."
	fi

	start_replication_heartbeat

	echo
	cmd_status
}

# 4. 스택 중지 및 제거
cmd_down() {
	stop_replication_heartbeat
	detect_compose
	info "Air Orca 온프레미스 모니터링 스택을 중지하고 컨테이너를 제거합니다..."
	"${COMPOSE_CMD[@]}" down
	success "스택이 중지되었습니다. (영구 볼륨 데이터는 유지됩니다)"
}

# 5. 스택 재시작
cmd_restart() {
	detect_compose
	local service="${1:-}"
	if [[ -n "$service" ]]; then
		info "서비스 '${service}'를 재시작합니다..."
		"${COMPOSE_CMD[@]}" restart "$service"
	else
		info "전체 모니터링 스택을 재시작합니다..."
		"${COMPOSE_CMD[@]}" restart
	fi
	cmd_status
}

# 6. 상태 및 접속 정보 확인
cmd_status() {
	detect_compose
	echo -e "${BOLD}=== 컨테이너 상태 ===${NC}"
	"${COMPOSE_CMD[@]}" ps

	local host_ip port bind_ip cidr
	host_ip="$(get_env_val MONITORING_HOST_IP "172.16.10.100")"
	port="$(get_env_val NGINX_HTTPS_PORT "8443")"
	bind_ip="$(get_env_val NGINX_BIND_IP "127.0.0.1")"
	cidr="$(get_env_val IT_TEAM_ALLOWED_CIDR "172.16.20.0/24")"

	local hb_status="미실행"
	if [[ -f "$HEARTBEAT_PID_FILE" ]]; then
		local hb_pid
		hb_pid="$(cat "$HEARTBEAT_PID_FILE" 2>/dev/null || true)"
		if [[ -n "$hb_pid" ]] && kill -0 "$hb_pid" 2>/dev/null; then
			hb_status="실행 중 (PID: ${hb_pid})"
		fi
	fi

	echo
	echo -e "${BOLD}=== 접속 안내 ===${NC}"
	echo "  • Grafana URL   : https://${host_ip}:${port}/d/orca-onprem-db"
	echo "  • Nginx 바인딩  : ${bind_ip}:${port} (허용 대역: ${cidr})"
	echo "  • 복제 하트비트 : ${hb_status}"
	if [[ "$bind_ip" == "127.0.0.1" ]]; then
		warn "NGINX_BIND_IP가 127.0.0.1로 설정되어 있어 외부 VM 접속 시 .env에 NGINX_BIND_IP=0.0.0.0 또는 ${host_ip} 설정이 필요할 수 있습니다."
	fi
}

# 7. 로그 확인
cmd_logs() {
	detect_compose
	local service="${1:-}"
	if [[ -n "$service" ]]; then
		"${COMPOSE_CMD[@]}" logs -f --tail=100 "$service"
	else
		"${COMPOSE_CMD[@]}" logs -f --tail=100
	fi
}

# 8. Prometheus 설정 및 알람 규칙 테스트
cmd_test() {
	detect_compose
	info "Prometheus 설정(prometheus.yml)을 검사합니다..."
	"${COMPOSE_CMD[@]}" exec -T prometheus /bin/promtool check config /etc/prometheus/prometheus.yml

	echo
	info "Prometheus 알람 규칙(replication.yml)을 테스트합니다..."
	"${COMPOSE_CMD[@]}" exec -T prometheus /bin/promtool test rules /etc/prometheus/rules/tests/replication.yml

	success "모든 Prometheus 검증 테스트를 통과했습니다."
}

# 도움말
cmd_help() {
	cat <<EOF
${BOLD}Air Orca 온프레미스 모니터링 관리 스크립트${NC}

사용법:
  ./run.sh                 대화형 메뉴 실행
  ./run.sh <명령어> [인자]  지정된 명령어 바로 실행

명령어:
  init               .env 파일 생성 및 필수 환경변수(DB 계정, Grafana 비밀번호 등) 설정
  cert [IP]          Nginx용 자체 서명 TLS 인증서 생성/갱신
  up                 사전 점검 후 7개 모니터링 컨테이너 백그라운드 실행
  down               컨테이너 중지 및 제거 (볼륨 유지)
  restart [서비스]   전체 또는 특정 서비스 재시작 (예: ./run.sh restart grafana)
  status             컨테이너 상태 및 접속 URL 확인
  logs [서비스]      실시간 로그 확인 (예: ./run.sh logs mysqld-exporter)
  test               Prometheus 설정 및 알람 규칙(promtool) 검증
  help               도움말 표시
EOF
}

# 대화형 메뉴
interactive_menu() {
	while true; do
		echo
		echo -e "${BOLD}==================================================${NC}"
		echo -e "${BOLD}  Air Orca 온프레미스 모니터링 스택 관리${NC}"
		echo -e "${BOLD}==================================================${NC}"
		echo "  1) 초기 환경 설정 (.env 생성 및 입력)"
		echo "  2) TLS 인증서 생성/갱신"
		echo "  3) 모니터링 스택 시작 (사전 점검 + up -d)"
		echo "  4) 모니터링 스택 중지 (down)"
		echo "  5) 모니터링 스택 재시작 (restart)"
		echo "  6) 컨테이너 상태 및 접속 URL 확인"
		echo "  7) 실시간 로그 보기"
		echo "  8) Prometheus 설정 및 알람 규칙 테스트"
		echo "  0) 종료"
		echo "--------------------------------------------------"
		read -rp "번호를 선택하세요 [0-8]: " choice
		echo

		case "$choice" in
		1) cmd_init ;;
		2)
			read -rp "인증서에 넣을 VM IP (엔터 시 .env 값 사용): " cert_ip
			cmd_cert "$cert_ip"
			;;
		3) cmd_up ;;
		4) cmd_down ;;
		5)
			read -rp "재시작할 서비스명 (전체 재시작은 엔터): " svc
			cmd_restart "$svc"
			;;
		6) cmd_status ;;
		7)
			read -rp "로그를 볼 서비스명 (전체는 엔터, 종료는 Ctrl+C): " svc
			cmd_logs "$svc" || true
			;;
		8) cmd_test ;;
		0) exit 0 ;;
		*) warn "올바른 번호(0-8)를 입력하세요." ;;
		esac
	done
}

# 메인 진입점
main() {
	local cmd="${1:-}"
	if [[ -z "$cmd" ]]; then
		interactive_menu
		exit 0
	fi
	shift || true

	case "$cmd" in
	init) cmd_init "$@" ;;
	cert) cmd_cert "$@" ;;
	up | start) cmd_up "$@" ;;
	down | stop) cmd_down "$@" ;;
	restart) cmd_restart "$@" ;;
	status | ps) cmd_status "$@" ;;
	logs) cmd_logs "$@" ;;
	test) cmd_test "$@" ;;
	help | -h | --help) cmd_help ;;
	*)
		error "알 수 없는 명령어입니다: $cmd"
		echo
		cmd_help
		exit 1
		;;
	esac
}

main "$@"
