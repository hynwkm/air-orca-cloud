#!/usr/bin/env bash
# ==============================================================================
# Air Orca 온프레미스 WAS ↔ RDS Proxy 및 MySQL Replica ↔ Aurora 복제 자동 연결 스크립트
# - 위치: infra/onprem/sync-db.sh
# - 실행: sudo -E bash sync-db.sh [--skip-vpn-check]
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
AWS_DIR="$SCRIPT_DIR/../aws"
WAS_DIR="$SCRIPT_DIR/onprem-3tier/onprem-was-failover"
DB_DIR="$SCRIPT_DIR/onprem-3tier/onprem-db"

SKIP_VPN_CHECK=false
SKIP_VPN_SETUP=false
for arg in "$@"; do
  case "$arg" in
    --skip-vpn-check) SKIP_VPN_CHECK=true ;;
    --skip-vpn-setup) SKIP_VPN_SETUP=true ;;
    -h|--help)
      echo "사용법: sudo -E bash sync-db.sh [--skip-vpn-setup] [--skip-vpn-check]"
      exit 0
      ;;
    *)
      echo "알 수 없는 옵션: $arg" >&2
      echo "사용법: sudo -E bash sync-db.sh [--skip-vpn-setup] [--skip-vpn-check]" >&2
      exit 1
      ;;
  esac
done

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

[[ $EUID -eq 0 ]] || die "root 또는 sudo 권한으로 실행해야 합니다 (예: sudo -E bash sync-db.sh)."
for cmd in aws terraform docker python3; do
  command -v "$cmd" >/dev/null 2>&1 || die "필수 명령어를 찾을 수 없습니다: $cmd"
done

if ! docker ps --format '{{.Names}}' | grep -qx "mysql-replica"; then
  die "mysql-replica 컨테이너가 실행 중이지 않습니다. 먼저 up.sh를 실행하세요."
fi

setup_and_connect_vpn() {
  log_info "=== [0/3] AWS Terraform 출력 기반 VPN(Libreswan) 자동 설정 및 연결 ==="

  if ! command -v ipsec >/dev/null 2>&1; then
    if command -v dnf >/dev/null 2>&1; then
      log_info "libreswan(ipsec)이 없어 자동 설치합니다..."
      dnf -y install libreswan
    else
      die "ipsec 명령어가 없습니다. libreswan을 먼저 설치하세요."
    fi
  fi

  local vpn_id vpc_cidr xml_out
  vpn_id="$(terraform -chdir="$AWS_DIR" output -raw vpn_connection_id 2>/dev/null || true)"
  [[ -n "$vpn_id" && "$vpn_id" != "null" && "$vpn_id" != *"No outputs found"* ]] || die "Terraform output에서 vpn_connection_id를 가져오지 못했습니다. enable_vpn=true로 배포되었는지 확인하세요."

  vpc_cidr="$(terraform -chdir="$AWS_DIR" output -raw vpc_cidr 2>/dev/null || true)"
  [[ -n "$vpc_cidr" && "$vpc_cidr" != *"No outputs found"* ]] || die "Terraform output에서 vpc_cidr를 가져오지 못했습니다."

  xml_out="$(aws ec2 describe-vpn-connections \
    --vpn-connection-ids "$vpn_id" \
    --query 'VpnConnections[0].CustomerGatewayConfiguration' \
    --output text)"
  [[ -n "$xml_out" && "$xml_out" != "None" ]] || die "VPN($vpn_id)의 CustomerGatewayConfiguration을 조회하지 못했습니다."

  local cgw_ip t1_ip t1_psk t2_ip t2_psk
  read -r cgw_ip t1_ip t1_psk t2_ip t2_psk <<<"$(python3 -c '
import sys, xml.etree.ElementTree as ET
root = ET.fromstring(sys.stdin.read())
tunnels = root.findall("ipsec_tunnel")
if len(tunnels) < 2:
    sys.exit(1)
def pick(node):
    return (
        node.findtext("customer_gateway/tunnel_outside_address/ip_address") or "",
        node.findtext("vpn_gateway/tunnel_outside_address/ip_address") or "",
        node.findtext("ike/pre_shared_key") or "",
    )
cgw1, vgw1, psk1 = pick(tunnels[0])
cgw2, vgw2, psk2 = pick(tunnels[1])
print(cgw1, vgw1, psk1, vgw2, psk2)
' <<<"$xml_out")"
  [[ -n "$cgw_ip" && -n "$t1_ip" && -n "$t1_psk" && -n "$t2_ip" && -n "$t2_psk" ]] || die "VPN XML에서 터널 정보(CGW IP, Tunnel IP, PSK)를 추출하지 못했습니다."

  local route_line default_if local_ip
  route_line="$(ip route get "$t1_ip" 2>/dev/null | head -n1 || true)"
  default_if="$(awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}' <<<"$route_line")"
  local_ip="$(awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}' <<<"$route_line")"
  [[ -n "$default_if" && -n "$local_ip" ]] || die "VPN 대상($t1_ip)으로 나가는 기본 인터페이스 및 로컬 IP를 확인하지 못했습니다."

  if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
    if ! firewall-cmd --list-services | tr ' ' '\n' | grep -qx "ipsec"; then
      log_info "firewalld에 ipsec(UDP 500/4500) 허용 규칙을 추가합니다..."
      firewall-cmd --permanent --add-service=ipsec >/dev/null
      firewall-cmd --permanent --add-port=500/udp >/dev/null
      firewall-cmd --permanent --add-port=4500/udp >/dev/null
      firewall-cmd --reload >/dev/null
    fi
  fi

  sysctl -w net.ipv4.ip_forward=1 >/dev/null
  sysctl -w net.ipv4.conf.all.rp_filter=0 >/dev/null
  sysctl -w net.ipv4.conf.default.rp_filter=0 >/dev/null
  sysctl -w "net.ipv4.conf.${default_if}.rp_filter=0" >/dev/null

  install -d -m 755 /etc/ipsec.d
  cat <<EOF >/etc/ipsec.d/aws.conf
conn aws-common
    overlapip=yes
    authby=secret
    ike=aes256-sha2_256;modp2048
    esp=aes256-sha2_256;modp2048
    ikelifetime=8h
    salifetime=1h
    left=%defaultroute
    leftid=${cgw_ip}
    leftsubnet=${local_ip}/32
    leftsourceip=${local_ip}
    rightsubnet=${vpc_cidr}
    mtu=1400
    dpddelay=30
    dpdaction=restart

conn aws-tunnel1
    right=${t1_ip}
    ipsec-interface=1
    metric=100
    auto=start
    also=aws-common

conn aws-tunnel2
    right=${t2_ip}
    ipsec-interface=2
    metric=200
    auto=start
    also=aws-common
EOF

  cat <<EOF >/etc/ipsec.d/aws.secrets
${cgw_ip} ${t1_ip} : PSK "${t1_psk}"
${cgw_ip} ${t2_ip} : PSK "${t2_psk}"
EOF
  chmod 600 /etc/ipsec.d/aws.secrets

  log_info "ipsec 서비스 재기동 및 터널 협상 대기 중 (CGW=${cgw_ip}, LOCAL=${local_ip}, VPC=${vpc_cidr})..."
  systemctl enable ipsec >/dev/null 2>&1 || true
  systemctl restart ipsec

  local connected=false
  for _ in $(seq 1 45); do
    if ipsec whack --trafficstatus 2>/dev/null | grep -q "aws-tunnel"; then
      connected=true
      break
    fi
    sleep 1
  done

  if [[ "$connected" == true ]]; then
    log_ok "VPN 터널 연결 완료"
    ipsec whack --trafficstatus
  else
    log_err "45초 내에 VPN 터널이 연결되지 않았습니다. 최근 IPsec 로그:"
    journalctl -u ipsec -n 25 --no-pager >&2 || true
    die "VPN 터널(aws-tunnel) 연결에 실패했습니다. 공인 IP(${cgw_ip})와 NAT(UDP 500/4500) 상태를 확인하세요."
  fi
}

if [[ "$SKIP_VPN_SETUP" == false && "$SKIP_VPN_CHECK" == false ]]; then
  setup_and_connect_vpn
elif [[ "$SKIP_VPN_CHECK" == false ]]; then
  if command -v ipsec >/dev/null 2>&1; then
    if ! { ipsec whack --trafficstatus 2>/dev/null || true; ipsec whack --briefconnectionstatus 2>/dev/null || true; } | grep -q "aws-tunnel"; then
      die "VPN 터널(aws-tunnel)이 연결되어 있지 않습니다. ipsec 상태를 확인하거나 --skip-vpn-check 옵션을 사용하세요."
    fi
    log_ok "VPN 터널 연결 확인 완료"
  else
    log_warn "ipsec 명령어가 없어 VPN 터널 확인을 건너뜁니다."
  fi
fi

get_secret_pw() {
  local prefix="$1"
  local sid sjson
  sid="$(aws secretsmanager list-secrets \
    --query "SecretList[?starts_with(Name, '${prefix}')].Name | [0]" \
    --output text 2>/dev/null || true)"
  [[ -n "$sid" && "$sid" != "None" ]] || die "Secrets Manager에서 '${prefix}*' 시크릿을 찾지 못했습니다."
  sjson="$(aws secretsmanager get-secret-value --secret-id "$sid" --query SecretString --output text)"
  python3 -c 'import json,sys; print(json.load(sys.stdin)["password"])' <<<"$sjson"
}

log_info "=== [1/3] AWS 엔드포인트 및 시크릿 조회 ==="
PROXY_EP="$(aws rds describe-db-proxies --db-proxy-name air-orca-proxy --query 'DBProxies[0].Endpoint' --output text)"
[[ -n "$PROXY_EP" && "$PROXY_EP" != "None" ]] || die "RDS Proxy(air-orca-proxy) 엔드포인트를 조회하지 못했습니다."

AURORA_EP="$(terraform -chdir="$AWS_DIR" output -raw aurora_writer_endpoint 2>/dev/null || true)"
[[ -n "$AURORA_EP" && "$AURORA_EP" != *"No outputs found"* ]] || die "Aurora Writer 엔드포인트를 조회하지 못했습니다."

STAFF_PW="$(get_secret_pw "air-orca/orca_staff-")"
REPL_PW="$(get_secret_pw "air-orca/orca_repl-")"

MYSQL_ROOT_PW_FILE="$DB_DIR/.secrets/mysql_root_password.txt"
[[ -s "$MYSQL_ROOT_PW_FILE" ]] || die "로컬 MySQL root 비밀번호 파일이 없습니다: $MYSQL_ROOT_PW_FILE"
MYSQL_PWD_LOCAL="$(tr -d '\r\n' <"$MYSQL_ROOT_PW_FILE")"
log_ok "AWS 엔드포인트 및 시크릿 조회 완료"

log_info "=== [2/3] 온프레미스 WAS ↔ RDS Proxy 연동 ==="
cd "$WAS_DIR"
install -d -o root -g 10001 -m 750 .secrets
printf '%s\n' "$STAFF_PW" >.secrets/orca_staff_password.txt
chown root:10001 .secrets/orca_staff_password.txt
chmod 640 .secrets/orca_staff_password.txt

if [[ -f .env ]]; then
  if grep -qE '^AWS_DB_HOST=' .env; then
    sed -i "s|^AWS_DB_HOST=.*|AWS_DB_HOST=${PROXY_EP}|" .env
  else
    printf "\nAWS_DB_HOST=%s\n" "$PROXY_EP" >>.env
  fi
fi

docker compose up -d --no-build --force-recreate was
log_ok "WAS 컨테이너 RDS Proxy(${PROXY_EP}) 연동 및 재기동 완료"

log_info "=== [3/3] MySQL Replica ↔ Aurora 초기 동기화 및 복제 연결 ==="
DUMP_FILE="$(mktemp /tmp/aurora_sync.XXXXXX.sql)"
trap 'rm -f "$DUMP_FILE"' EXIT

docker exec -e MYSQL_PWD="$STAFF_PW" mysql-replica \
  mysqldump -h "$AURORA_EP" -u orca_staff --ssl-mode=REQUIRED \
  --single-transaction --no-tablespaces --set-gtid-purged=OFF \
  --no-create-info --replace airline >"$DUMP_FILE"

docker exec -e MYSQL_PWD="$MYSQL_PWD_LOCAL" -i mysql-replica \
  mysql -uroot --init-command="SET FOREIGN_KEY_CHECKS=0;" -D airline <"$DUMP_FILE"
rm -f "$DUMP_FILE"

read -r BIN_FILE BIN_POS <<<"$(docker exec -e MYSQL_PWD="$REPL_PW" mysql-replica \
  mysql -h "$AURORA_EP" -u orca_repl --ssl-mode=REQUIRED -Nse 'SHOW MASTER STATUS' | awk '{print $1, $2}')"
[[ -n "$BIN_FILE" && -n "$BIN_POS" ]] || die "Aurora SHOW MASTER STATUS에서 Binlog 위치를 가져오지 못했습니다."

docker exec -e MYSQL_PWD="$MYSQL_PWD_LOCAL" -i mysql-replica mysql -uroot -e \
  "STOP REPLICA; RESET REPLICA ALL; CHANGE REPLICATION SOURCE TO SOURCE_HOST='${AURORA_EP}', SOURCE_PORT=3306, SOURCE_USER='orca_repl', SOURCE_PASSWORD='${REPL_PW}', SOURCE_LOG_FILE='${BIN_FILE}', SOURCE_LOG_POS=${BIN_POS}, SOURCE_SSL=1, SOURCE_HEARTBEAT_PERIOD=2, SOURCE_CONNECT_RETRY=3, SOURCE_RETRY_COUNT=86400; START REPLICA;"

REPL_STATUS=""
for _ in $(seq 1 15); do
  REPL_STATUS="$(docker exec -e MYSQL_PWD="$MYSQL_PWD_LOCAL" -i mysql-replica mysql -uroot -e "SHOW REPLICA STATUS\G")"
  if echo "$REPL_STATUS" | grep -q "Replica_IO_Running: Yes" && echo "$REPL_STATUS" | grep -q "Replica_SQL_Running: Yes"; then
    break
  fi
  sleep 1
done

echo "$REPL_STATUS" | grep -E "Replica_IO_Running|Replica_SQL_Running|Seconds_Behind_Source|Last_IO_Error|Last_SQL_Error"

if echo "$REPL_STATUS" | grep -q "Replica_IO_Running: Yes" && echo "$REPL_STATUS" | grep -q "Replica_SQL_Running: Yes"; then
  log_ok "MySQL Replica ↔ Aurora 복제 연결이 정상 가동 중입니다."
else
  die "복제 스레드 상태(Yes/Yes) 확인에 실패했습니다. 위 오류 메시지를 확인하세요."
fi
