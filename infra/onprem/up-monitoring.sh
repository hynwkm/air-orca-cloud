#!/usr/bin/env bash
# ==============================================================================
# Air Orca 온프레미스 모니터링 스택 실행 및 관리 스크립트
# - 위치: infra/onprem/up-monitoring.sh (up.sh와 동일 위치)
# - 실행 시 Grafana 관리자 비밀번호 입력(또는 GRAFANA_ADMIN_PASSWORD 환경변수) 후
#   onprem-MT/run.sh를 통해 모니터링 스택(Grafana·Prometheus·Loki·Alloy) 기동
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
MT_DIR="$SCRIPT_DIR/onprem-MT"
RUN_SCRIPT="$MT_DIR/run.sh"
ENV_FILE="$MT_DIR/.env"
ENV_EXAMPLE="$MT_DIR/.env.example"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info() { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()   { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn() { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()  { echo -e "${RED}[ERROR]${NC} $*" >&2; }
die()      { log_err "$*"; exit 1; }

[[ -f "$RUN_SCRIPT" ]] || die "모니터링 실행 스크립트를 찾을 수 없습니다: $RUN_SCRIPT"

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

ensure_env_file() {
  if [[ ! -f "$ENV_FILE" ]]; then
    [[ -f "$ENV_EXAMPLE" ]] || die ".env 및 .env.example 파일이 없습니다: $MT_DIR"
    (umask 077 && cp "$ENV_EXAMPLE" "$ENV_FILE")
    chmod 600 "$ENV_FILE"
    log_ok ".env.example을 복사하여 onprem-MT/.env 파일을 생성했습니다 (권한 600)."
  else
    chmod 600 "$ENV_FILE"
  fi
}

ensure_grafana_admin_password() {
  ensure_env_file

  local current_pw
  current_pw="$(get_env_val GRAFANA_ADMIN_PASSWORD "")"
  if [[ -n "$current_pw" && "$current_pw" != "change-me-strong-password" ]]; then
    return 0
  fi

  local input_pw=""
  if [[ -n "${GRAFANA_ADMIN_PASSWORD:-}" ]]; then
    input_pw="$GRAFANA_ADMIN_PASSWORD"
    log_info "환경변수 GRAFANA_ADMIN_PASSWORD를 사용해 Grafana 관리자 비밀번호를 설정합니다."
  elif [[ -t 0 ]]; then
    while true; do
      read -rsp "Grafana 관리자 비밀번호 입력 (GRAFANA_ADMIN_PASSWORD): " input_pw
      echo
      if [[ -z "$input_pw" ]]; then
        log_warn "비밀번호는 비워둘 수 없습니다. 다시 입력하세요."
        continue
      fi
      if [[ "$input_pw" == *"'"* ]]; then
        log_warn "작은따옴표(')는 사용할 수 없습니다. 다른 비밀번호를 입력하세요."
        continue
      fi
      local confirm_pw=""
      read -rsp "Grafana 관리자 비밀번호 확인: " confirm_pw
      echo
      if [[ "$input_pw" != "$confirm_pw" ]]; then
        log_warn "비밀번호가 일치하지 않습니다. 다시 입력하세요."
        continue
      fi
      break
    done
  else
    input_pw="$(head -c 1024 /dev/urandom | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-20)"
    log_warn "비대화형 실행: Grafana 관리자 비밀번호를 자동 생성했습니다 (admin / ${input_pw})."
  fi

  set_env_val "GRAFANA_ADMIN_PASSWORD" "'${input_pw}'"
  unset input_pw
  log_ok "Grafana 관리자 비밀번호를 onprem-MT/.env에 저장했습니다."
}

usage() {
  cat <<'EOF'
사용법: sudo bash up-monitoring.sh [명령어] [인자]
  (기본 명령어는 up이며, Grafana 관리자 비밀번호가 미설정이면 입력 프롬프트가 표시됩니다.
   GRAFANA_ADMIN_PASSWORD 환경변수로도 전달 가능합니다.)

명령어:
  up (기본값)        관리자 비밀번호 확인 후 모니터링 스택 기동
  down               모니터링 스택 중지 및 컨테이너 제거 (볼륨 유지)
  restart [서비스]   전체 또는 특정 서비스 재시작
  status             컨테이너 상태 및 접속 URL 확인
  logs [서비스]      실시간 로그 확인
  cert [IP]          Nginx용 자체 서명 TLS 인증서 생성/갱신
  init               onprem-MT/.env 대화형 상세 설정
  test               Prometheus 설정 및 알람 규칙 검증
  help               도움말 출력
EOF
}

main() {
  local cmd="${1:-up}"
  if [[ $# -gt 0 ]]; then
    shift
  fi

  case "$cmd" in
    -h|--help|help)
      usage
      exit 0
      ;;
    up|start)
      log_info "=== 온프레미스 모니터링 (Grafana·Prometheus·Loki·Alloy) 기동 ==="
      ensure_grafana_admin_password
      bash "$RUN_SCRIPT" up "$@"
      ;;
    *)
      bash "$RUN_SCRIPT" "$cmd" "$@"
      ;;
  esac
}

main "$@"
