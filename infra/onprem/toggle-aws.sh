#!/usr/bin/env bash
set -euo pipefail

# ==========================================
# AWS 연결 차단/복구 토글 스크립트 (시연용)
# - 차단 규칙이 없으면: AWS 연결 차단 (cut)
# - 차단 규칙이 있으면: AWS 연결 복구 (restore)
# ==========================================
AWS_VPC_CIDR="10.0.0.0/16"

# API Gateway, Aurora 퍼블릭 엔드포인트 등 도메인 기반 차단이 필요하면 추가
AWS_HOSTS=(
  # "xxxxxxxxxx.execute-api.ap-northeast-2.amazonaws.com"
)

# REJECT: 즉시 연결 거부 (빠른 장애 전환 시연용)
# DROP  : 패킷 무응답 (실제 회선 단절 타임아웃 시연용)
TARGET="REJECT"
COMMENT="airorca-aws-cut"
CHAINS=(DOCKER-USER OUTPUT)

if [[ $EUID -ne 0 ]]; then
  echo "[ERROR] 이 스크립트는 root 또는 sudo 권한으로 실행해야 합니다." >&2
  exit 1
fi

is_cut_active() {
  local chain
  for chain in "${CHAINS[@]}"; do
    if iptables -L "$chain" >/dev/null 2>&1; then
      if iptables -S "$chain" | grep -qF -- "$COMMENT"; then
        return 0
      fi
    fi
  done
  return 1
}

block_dest() {
  local dest="$1"
  local chain
  for chain in "${CHAINS[@]}"; do
    if iptables -L "$chain" >/dev/null 2>&1; then
      iptables -C "$chain" -d "$dest" -m comment --comment "$COMMENT" -j "$TARGET" 2>/dev/null \
        || iptables -I "$chain" 1 -d "$dest" -m comment --comment "$COMMENT" -j "$TARGET"
    fi
  done
}

do_cut() {
  if [[ -n "$AWS_VPC_CIDR" ]]; then
    block_dest "$AWS_VPC_CIDR"
  fi

  local host ip
  for host in "${AWS_HOSTS[@]}"; do
    while IFS= read -r ip; do
      [[ -n "$ip" ]] && block_dest "${ip}/32"
    done < <(getent ahostsv4 "$host" | awk '{print $1}' | sort -u)
  done

  echo "[OK] AWS 연결 차단 완료 ($TARGET)"
}

do_restore() {
  local removed=0
  local chain rule
  for chain in "${CHAINS[@]}"; do
    if iptables -L "$chain" >/dev/null 2>&1; then
      while IFS= read -r rule; do
        [[ -n "$rule" ]] || continue
        read -r -a args <<<"${rule#-A }"
        iptables -D "${args[@]}"
        removed=$((removed + 1))
      done < <(iptables -S "$chain" | grep -F -- "$COMMENT" || true)
    fi
  done

  echo "[OK] AWS 연결 복구 완료 (제거된 차단 규칙: ${removed}개)"
}

main() {
  local mode="${1:-toggle}"
  case "$mode" in
    toggle)
      if is_cut_active; then
        do_restore
      else
        do_cut
      fi
      ;;
    cut)
      do_cut
      ;;
    restore)
      do_restore
      ;;
    status)
      if is_cut_active; then
        echo "[STATUS] 현재 AWS 연결 차단 상태입니다."
      else
        echo "[STATUS] 현재 AWS 연결 정상(허용) 상태입니다."
      fi
      ;;
    -h|--help|help)
      echo "사용법: sudo bash $(basename "$0") [toggle|cut|restore|status]"
      echo "  (인자 없이 실행하면 차단 ↔ 복구가 자동으로 전환됩니다)"
      ;;
    *)
      echo "[ERROR] 알 수 없는 명령어입니다: $mode" >&2
      exit 1
      ;;
  esac
}

main "$@"
