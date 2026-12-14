#!/usr/bin/env bash
set -euo pipefail

# ==========================================
# AWS 연결 복구 스크립트 (cut-aws.sh 차단 해제)
# ==========================================
COMMENT="airorca-aws-cut"
removed=0

for chain in DOCKER-USER OUTPUT; do
	if iptables -L "$chain" >/dev/null 2>&1; then
		while IFS= read -r rule; do
			[[ -n "$rule" ]] || continue
			# -A <CHAIN> ... -> -D <CHAIN> ... 형태로 안전하게 삭제
			read -r -a args <<<"${rule#-A }"
			iptables -D "${args[@]}"
			removed=$((removed + 1))
		done < <(iptables -S "$chain" | grep -F -- "$COMMENT" || true)
	fi
done

echo "[OK] AWS 연결 복구 완료 (제거된 차단 규칙: ${removed}개)"
