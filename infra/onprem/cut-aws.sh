#!/usr/bin/env bash
set -euo pipefail

# ==========================================
# AWS 연결 즉시 차단 스크립트 (시연용 단발 실행)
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

block_dest() {
  local dest="$1"
  for chain in DOCKER-USER OUTPUT; do
    if iptables -L "$chain" >/dev/null 2>&1; then
      iptables -C "$chain" -d "$dest" -m comment --comment "$COMMENT" -j "$TARGET" 2>/dev/null \
        || iptables -I "$chain" 1 -d "$dest" -m comment --comment "$COMMENT" -j "$TARGET"
    fi
  done
}

# 1. AWS VPC(VPN) 대역 차단
if [[ -n "$AWS_VPC_CIDR" ]]; then
  block_dest "$AWS_VPC_CIDR"
fi

# 2. 지정된 AWS 도메인 IP 차단
for host in "${AWS_HOSTS[@]}"; do
  while IFS= read -r ip; do
    [[ -n "$ip" ]] && block_dest "${ip}/32"
  done < <(getent ahostsv4 "$host" | awk '{print $1}' | sort -u)
done

echo "[OK] AWS 연결 차단 완료 ($TARGET)"
