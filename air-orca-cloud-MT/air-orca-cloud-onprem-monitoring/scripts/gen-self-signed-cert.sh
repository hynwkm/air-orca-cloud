#!/usr/bin/env bash
set -euo pipefail

# 관리용 Nginx TLS 인증서 생성 스크립트 (접속 IP SAN 포함)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CERT_DIR="${SCRIPT_DIR}/../nginx/certs"
HOST_IP="${1:-${MONITORING_HOST_IP:-}}"
if [[ -z "$HOST_IP" && -f "$SCRIPT_DIR/../.env" ]]; then
  HOST_IP="$(sed -nE 's/^MONITORING_HOST_IP=([0-9.]+)[[:space:]]*$/\1/p' "$SCRIPT_DIR/../.env")"
fi
HOST_IP="${HOST_IP:-192.168.10.10}"

mkdir -p "${CERT_DIR}"

openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout "${CERT_DIR}/grafana.key" \
  -out "${CERT_DIR}/grafana.crt" \
  -subj "/CN=${HOST_IP}" \
  -addext "subjectAltName=IP:${HOST_IP}"

chmod 600 "${CERT_DIR}/grafana.key"
chmod 644 "${CERT_DIR}/grafana.crt"
echo "Generated TLS cert for IP ${HOST_IP} in ${CERT_DIR}"
