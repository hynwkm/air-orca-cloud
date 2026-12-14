#!/usr/bin/env bash
# ==============================================================================
# Air Orca 온프레미스 전체 스택 통합 부트스트랩 & 기동 스크립트 (Rocky Linux 10)
# - [1/4] OS 패키지(Java 21·Maven·Python3·SELinux), Docker Engine & Compose v2, Terraform 설치
# - [2/4] 단일 NIC 3개 대역(172.16.10/20/30.100/24) 고정 IP 및 IP 포워딩 설정
# - [3/4] firewalld 포트/NAT/포워딩 및 Docker DOCKER-USER 체인 우회 설정
# - [4/4] 빈 디스크 4개 자동 탐지 후 RAID 10(/dev/md0, XFS) 및 /srv/mysql-data 마운트
# - 이후 사내 DNS(CoreDNS) -> 3티어(DB/WAS/Web) -> 모니터링(Grafana 등) 순차 기동
# ==============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

# ----------------------------- 기본 설정값 ------------------------------------
SERVER_IP="172.16.10.100/24"
IT_IP="172.16.20.100/24"
EMP_IP="172.16.30.100/24"
IT_SUBNET="172.16.20.0/24"
EMP_SUBNET="172.16.30.0/24"

GATEWAY_IP=""                # 비워두면 현재 기본 게이트웨이 자동 감지, 없으면 172.16.10.1
DEFAULT_GATEWAY="172.16.10.1"
DNS_SERVERS="172.16.10.53 8.8.8.8"

CON_NAME=""                  # 비워두면 활성 유선 NIC의 NM 프로필 자동 감지
NIC_NAME=""                  # 비워두면 기본 라우트/활성 유선 NIC 자동 감지
RAID_DISKS=""                # 비워두면 OS/사용중 디스크 제외 빈 디스크 4개 자동 감지
RAID_DEV="/dev/md0"
MOUNT_POINT="/srv/mysql-data"

DOCKER_REPO_URL="https://download.docker.com/linux/rhel/docker-ce.repo"
HASHICORP_REPO_URL="https://rpm.releases.hashicorp.com/RHEL/hashicorp.repo"

AUTO_YES=false
DRY_RUN=false
SKIP_RAID=false
PREPARE=false

# ----------------------------- 출력 유틸리티 ----------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log_info()  { echo -e "${BLUE}[INFO]${NC} $*"; }
log_ok()    { echo -e "${GREEN}[OK]${NC} $*"; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*"; }
log_err()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }
die()       { log_err "$*"; exit 1; }

usage() {
  cat <<'EOF'
사용법: sudo bash up.sh [옵션]
  (최초 실행 시 진행 중 직원 계정 비밀번호 입력창이 표시되며, STAFF_PASSWORD 환경변수로도 전달 가능)

옵션:
  -y, --yes                 RAID 10 포맷 확인 프롬프트 없이 자동 진행
      --dry-run             실제 변경 없이 VM 사전작업 탐지 결과 및 실행 예정 작업만 출력
      --nic <장치명>        사용할 네트워크 인터페이스 지정 (예: ens160)
      --con-name <프로필명> NetworkManager 연결 프로필명 직접 지정
      --gateway <IP>        기본 게이트웨이 IP 지정 (기본: 자동 감지 또는 172.16.10.1)
      --dns "<IP1 IP2>"     DNS 서버 목록 지정 (기본: "172.16.10.53 8.8.8.8")
      --raid-disks "<목록>" RAID 10에 사용할 4개 디스크 지정 (예: "/dev/sdb /dev/sdc /dev/sdd /dev/sde")
      --skip-raid           RAID 10 및 마운트 단계 건너뛰기
      --prepare             3티어 이미지 강제 재빌드/재다운로드 (--prepare 전달)
  -h, --help                도움말 출력
EOF
}

# ----------------------------- 인자 파싱 --------------------------------------
while [[ $# -gt 0 ]]; do
  case "$1" in
    -y|--yes)       AUTO_YES=true; shift ;;
    --dry-run)      DRY_RUN=true; shift ;;
    --nic)          NIC_NAME="${2:-}"; shift 2 ;;
    --con-name)     CON_NAME="${2:-}"; shift 2 ;;
    --gateway)      GATEWAY_IP="${2:-}"; shift 2 ;;
    --dns)          DNS_SERVERS="${2:-}"; shift 2 ;;
    --raid-disks)   RAID_DISKS="${2:-}"; shift 2 ;;
    --skip-raid)    SKIP_RAID=true; shift ;;
    --prepare)      PREPARE=true; shift ;;
    -h|--help)      usage; exit 0 ;;
    *)              die "알 수 없는 옵션입니다: $1 (도움말: --help)" ;;
  esac
done

# ----------------------------- 사전 권한 확인 ---------------------------------
if [[ $EUID -ne 0 ]]; then
  die "이 스크립트는 root 또는 sudo 권한으로 실행해야 합니다."
fi

confirm_or_exit() {
  local msg="$1"
  if [[ "$AUTO_YES" == true || "$DRY_RUN" == true ]]; then
    return 0
  fi
  read -r -p "$msg [y/N]: " ans
  case "$ans" in
    [yY]|[yY][eE][sS]) return 0 ;;
    *) die "사용자에 의해 중단되었습니다." ;;
  esac
}

run_cmd() {
  if [[ "$DRY_RUN" == true ]]; then
    echo -e "${YELLOW}[DRY-RUN]${NC} $*"
  else
    "$@"
  fi
}

# ==============================================================================
# 1. OS 패키지, SELinux, Docker Engine & Compose v2, Terraform 설치/점검
# ==============================================================================
install_docker_engine() {
  log_info "공식 Docker 저장소에서 Docker Engine 및 Compose v2를 설치합니다."

  if [[ ! -f /etc/yum.repos.d/docker-ce.repo ]]; then
    run_cmd curl -fsSL "$DOCKER_REPO_URL" -o /etc/yum.repos.d/docker-ce.repo
  fi

  if rpm -q podman-docker >/dev/null 2>&1; then
    log_warn "충돌 패키지(podman-docker)를 제거합니다."
    run_cmd dnf remove -y podman-docker
  fi

  run_cmd dnf install -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-buildx-plugin \
    docker-compose-plugin

  run_cmd systemctl enable --now docker
}

install_terraform() {
  log_info "공식 HashiCorp 저장소에서 Terraform을 설치합니다."

  if [[ ! -f /etc/yum.repos.d/hashicorp.repo ]]; then
    run_cmd curl -fsSL "$HASHICORP_REPO_URL" -o /etc/yum.repos.d/hashicorp.repo
  fi

  run_cmd dnf install -y terraform
}

step_packages_and_docker() {
  log_info "=== [VM 1/4] OS 패키지, Docker 및 Terraform 설치/점검 ==="

  command -v dnf >/dev/null 2>&1 || die "dnf를 찾을 수 없습니다. Rocky Linux / RHEL 계열 환경인지 확인하세요."

  local pkgs=(
    git curl util-linux acl bind-utils mdadm NetworkManager firewalld
    java-21-openjdk-devel maven python3 python3-pip
  )

  if command -v getenforce >/dev/null 2>&1; then
    local selinux_mode
    selinux_mode="$(getenforce || true)"
    log_info "현재 SELinux 상태: ${selinux_mode}"
    if [[ "$selinux_mode" == "Enforcing" || "$selinux_mode" == "Permissive" ]]; then
      pkgs+=(policycoreutils-python-utils)
    fi
  fi

  local missing_pkgs=()
  for p in "${pkgs[@]}"; do
    if ! rpm -q "$p" >/dev/null 2>&1; then
      missing_pkgs+=("$p")
    fi
  done

  if [[ ${#missing_pkgs[@]} -gt 0 ]]; then
    log_info "미설치 패키지 설치: ${missing_pkgs[*]}"
    run_cmd dnf install -y "${missing_pkgs[@]}"
  else
    log_ok "필수 OS 패키지가 모두 이미 설치되어 있습니다."
  fi

  if ! command -v docker >/dev/null 2>&1; then
    install_docker_engine
  else
    log_ok "Docker Engine 이미 설치됨"
    if ! systemctl is-active --quiet docker; then
      log_warn "Docker 서비스가 중지되어 있습니다. 시작을 시도합니다."
      run_cmd systemctl enable --now docker
    fi
  fi

  if [[ "$DRY_RUN" == true ]] && ! command -v docker >/dev/null 2>&1; then
    log_info "[DRY-RUN] Docker 설치 후 docker compose --wait-timeout 지원 여부를 확인합니다."
  else
    if ! docker compose version >/dev/null 2>&1 || ! docker compose up --help 2>&1 | grep -q -- '--wait-timeout'; then
      log_warn "docker compose v2(--wait-timeout 지원)가 없어 설치/업데이트를 진행합니다."
      install_docker_engine
    fi

    if [[ "$DRY_RUN" == false ]]; then
      systemctl is-active --quiet docker || die "Docker 서비스 시작에 실패했습니다."
      docker compose up --help 2>&1 | grep -q -- '--wait-timeout' || \
        die "Docker Compose 버전이 --wait-timeout 옵션을 지원하지 않습니다."
      log_ok "Docker Engine 및 Compose 확인 완료 ($(docker compose version --short 2>/dev/null || echo 'supported'))"
    fi
  fi

  if ! command -v terraform >/dev/null 2>&1; then
    install_terraform
  else
    log_ok "Terraform 이미 설치됨 ($(terraform version | head -n 1))"
  fi
}

# ==============================================================================
# 2. 네트워크(단일 NIC 3개 대역 고정 IP) 및 IP 포워딩 설정
# ==============================================================================
detect_network_profile() {
  if [[ -z "$NIC_NAME" ]]; then
    NIC_NAME="$(ip -4 route show default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}')"
  fi
  if [[ -z "$NIC_NAME" ]]; then
    NIC_NAME="$(nmcli -t -f DEVICE,TYPE,STATE device | awk -F: '$2=="ethernet" && $3=="connected" {print $1; exit}')"
  fi
  if [[ -z "$NIC_NAME" ]]; then
    NIC_NAME="$(nmcli -t -f DEVICE,TYPE device | awk -F: '$2=="ethernet" {print $1; exit}')"
  fi
  [[ -n "$NIC_NAME" ]] || die "유선 네트워크 인터페이스(ethernet)를 자동으로 찾지 못했습니다. --nic 옵션으로 지정하세요."

  if [[ -z "$CON_NAME" ]]; then
    CON_NAME="$(nmcli -t -f NAME,DEVICE connection show --active | awk -F: -v dev="$NIC_NAME" '$2==dev {print $1; exit}')"
  fi
  if [[ -z "$CON_NAME" ]]; then
    CON_NAME="$(nmcli -t -f NAME,DEVICE connection show | awk -F: -v dev="$NIC_NAME" '$2==dev {print $1; exit}')"
  fi
  [[ -n "$CON_NAME" ]] || die "인터페이스 '${NIC_NAME}'에 연결된 NetworkManager 프로필을 찾지 못했습니다. --con-name으로 지정하세요."

  if [[ -z "$GATEWAY_IP" ]]; then
    local current_gw
    current_gw="$(ip -4 route show default dev "$NIC_NAME" 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="via"){print $(i+1); exit}}')"
    if [[ -n "$current_gw" ]]; then
      GATEWAY_IP="$current_gw"
    else
      GATEWAY_IP="$DEFAULT_GATEWAY"
    fi
  fi
}

step_network_and_forwarding() {
  log_info "=== [VM 2/4] 네트워크(3개 대역 고정 IP) 및 IP 포워딩 설정 ==="

  systemctl is-active --quiet NetworkManager || run_cmd systemctl enable --now NetworkManager
  detect_network_profile

  log_info "탐지된 NIC: ${NIC_NAME} | NM 프로필: '${CON_NAME}' | 게이트웨이: ${GATEWAY_IP}"

  local current_addrs
  current_addrs="$(nmcli -g ipv4.addresses connection show "$CON_NAME" 2>/dev/null || true)"

  if [[ "$current_addrs" == *"$SERVER_IP"* && "$current_addrs" == *"$IT_IP"* && "$current_addrs" == *"$EMP_IP"* ]]; then
    log_ok "3개 대역 IP(${SERVER_IP}, ${IT_IP}, ${EMP_IP})가 이미 '${CON_NAME}'에 설정되어 있습니다."
  else
    log_info "'${CON_NAME}' 프로필에 3개 대역 고정 IP를 적용합니다."
    run_cmd nmcli connection modify "$CON_NAME" \
      ipv4.method manual \
      ipv4.addresses "${SERVER_IP},${IT_IP},${EMP_IP}" \
      ipv4.gateway "$GATEWAY_IP" \
      ipv4.dns "$DNS_SERVERS"
    run_cmd nmcli connection up "$CON_NAME"
    log_ok "네트워크 IP 설정 적용 완료"
  fi

  local sysctl_file="/etc/sysctl.d/99-ip-forward.conf"
  if [[ -f "$sysctl_file" ]] && grep -Eq '^\s*net\.ipv4\.ip_forward\s*=\s*1\s*$' "$sysctl_file"; then
    log_ok "${sysctl_file} 이미 설정됨"
  else
    log_info "IP 포워딩 영구 설정 (${sysctl_file})"
    if [[ "$DRY_RUN" == true ]]; then
      echo -e "${YELLOW}[DRY-RUN]${NC} write 'net.ipv4.ip_forward = 1' -> ${sysctl_file}"
    else
      echo "net.ipv4.ip_forward = 1" > "$sysctl_file"
    fi
  fi

  if [[ "$(cat /proc/sys/net/ipv4/ip_forward)" != "1" ]]; then
    run_cmd sysctl --system >/dev/null
  fi

  if [[ "$DRY_RUN" == false ]]; then
    [[ "$(cat /proc/sys/net/ipv4/ip_forward)" == "1" ]] || die "IP 포워딩 활성화에 실패했습니다."
    log_ok "IP 포워딩 활성화 확인 완료 (ip_forward=1)"
  fi
}

# ==============================================================================
# 3. firewalld 및 Docker DOCKER-USER 포워딩 설정
# ==============================================================================
step_firewall_and_docker_forward() {
  log_info "=== [VM 3/4] firewalld 및 DOCKER-USER 포워딩 설정 ==="

  run_cmd systemctl enable --now firewalld

  local changed=false
  local fw_cmds=(
    "--add-service=dns"
    "--add-service=http"
    "--add-port=8443/tcp"
    "--add-masquerade"
    "--add-forward"
  )

  for rule in "${fw_cmds[@]}"; do
    local query_flag="${rule/--add-/--query-}"
    if ! firewall-cmd --permanent "$query_flag" >/dev/null 2>&1; then
      run_cmd firewall-cmd --permanent "$rule" >/dev/null
      changed=true
    fi
  done

  if [[ "$changed" == true ]]; then
    run_cmd firewall-cmd --reload >/dev/null
    log_ok "firewalld 규칙 적용 및 reload 완료"
  else
    log_ok "firewalld 필수 규칙이 이미 모두 적용되어 있습니다."
  fi

  if [[ "$DRY_RUN" == false ]] && ! iptables -L DOCKER-USER -n >/dev/null 2>&1; then
    die "iptables DOCKER-USER 체인이 없습니다. Docker 서비스 상태를 확인하세요."
  fi

  local ipt_rules=(
    "-s ${IT_SUBNET} -j ACCEPT"
    "-s ${EMP_SUBNET} -j ACCEPT"
    "-d ${IT_SUBNET} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT"
    "-d ${EMP_SUBNET} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT"
  )

  for r in "${ipt_rules[@]}"; do
    # shellcheck disable=SC2086
    if ! iptables -C DOCKER-USER $r 2>/dev/null; then
      # shellcheck disable=SC2086
      run_cmd iptables -I DOCKER-USER $r
    fi
  done
  log_ok "DOCKER-USER 즉시 포워딩 규칙 확인/적용 완료"

  local unit_file="/etc/systemd/system/docker-user-forward.service"
  if [[ "$DRY_RUN" == true ]]; then
    echo -e "${YELLOW}[DRY-RUN]${NC} create ${unit_file} & enable docker-user-forward.service"
  else
    cat > "$unit_file" <<EOF
[Unit]
Description=Allow internal subnets forwarding through DOCKER-USER
After=docker.service firewalld.service
Requires=docker.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c '\\
  iptables -C DOCKER-USER -s ${IT_SUBNET} -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER -s ${IT_SUBNET} -j ACCEPT; \\
  iptables -C DOCKER-USER -s ${EMP_SUBNET} -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER -s ${EMP_SUBNET} -j ACCEPT; \\
  iptables -C DOCKER-USER -d ${IT_SUBNET} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER -d ${IT_SUBNET} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT; \\
  iptables -C DOCKER-USER -d ${EMP_SUBNET} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT 2>/dev/null || iptables -I DOCKER-USER -d ${EMP_SUBNET} -m conntrack --ctstate RELATED,ESTABLISHED -j ACCEPT'

[Install]
WantedBy=multi-user.target
EOF
    systemctl daemon-reload
    systemctl enable --now docker-user-forward.service
    log_ok "docker-user-forward.service 등록 및 활성화 완료"
  fi
}

# ==============================================================================
# 4. DB용 RAID 10 구성 및 /srv/mysql-data 마운트
# ==============================================================================
detect_empty_raid_disks() {
  local candidates=()
  local disk

  while IFS= read -r disk; do
    [[ -n "$disk" ]] || continue

    if lsblk -npo MOUNTPOINT "$disk" 2>/dev/null | grep -qE '\S'; then
      continue
    fi
    local child_count
    child_count="$(lsblk -npo NAME "$disk" 2>/dev/null | wc -l)"
    if [[ "$child_count" -gt 1 ]]; then
      continue
    fi

    if wipefs -n "$disk" 2>/dev/null | grep -qE '\S'; then
      continue
    fi
    if blkid "$disk" >/dev/null 2>&1; then
      continue
    fi

    if [[ "$(lsblk -dnpo RO "$disk" 2>/dev/null | tr -d ' ')" == "1" ]]; then
      continue
    fi

    candidates+=("$disk")
  done < <(lsblk -dnpo NAME,TYPE | awk '$2=="disk" {print $1}' | sort)

  echo "${candidates[*]}"
}

step_raid10_mount() {
  log_info "=== [VM 4/4] DB용 RAID 10 구성 및 ${MOUNT_POINT} 마운트 ==="

  if [[ "$SKIP_RAID" == true ]]; then
    log_warn "--skip-raid 옵션으로 RAID 구성 단계를 건너뜁니다."
    return 0
  fi

  if findmnt -n -o SOURCE,FSTYPE,TARGET --mountpoint "$MOUNT_POINT" 2>/dev/null | grep -qE "^/dev/md[0-9]+\s+xfs\s+${MOUNT_POINT}$"; then
    log_ok "${MOUNT_POINT} 경로에 RAID XFS 볼륨이 이미 마운트되어 있습니다."
    findmnt -n -o SOURCE,FSTYPE,TARGET --mountpoint "$MOUNT_POINT"
    return 0
  fi

  if [[ -b "$RAID_DEV" ]]; then
    die "${RAID_DEV} 장치가 이미 존재하지만 ${MOUNT_POINT}에 마운트되어 있지 않습니다. 기존 데이터 확인 후 수동 마운트하거나 정리하세요."
  fi

  local selected_disks=()
  if [[ -n "$RAID_DISKS" ]]; then
    read -r -a selected_disks <<< "$RAID_DISKS"
  else
    local detected
    detected="$(detect_empty_raid_disks)"
    read -r -a selected_disks <<< "$detected"
  fi

  if [[ ${#selected_disks[@]} -ne 4 ]]; then
    log_err "RAID 10 구성에 사용할 순수 빈 디스크 4개를 찾지 못했습니다. (탐지된 개수: ${#selected_disks[@]}, 목록: ${selected_disks[*]:-없음})"
    log_info "현재 블록 디바이스 목록(lsblk):"
    lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT
    die "빈 디스크 4개가 연결되어 있는지 확인하거나 --raid-disks \"/dev/sdb /dev/sdc /dev/sdd /dev/sde\" 옵션으로 직접 지정하세요."
  fi

  log_info "RAID 10 대상 디스크 (4개): ${selected_disks[*]}"
  lsblk -o NAME,SIZE,MODEL,TYPE "${selected_disks[@]}" || true
  confirm_or_exit "위 4개 디스크로 RAID 10(${RAID_DEV})을 생성하고 XFS 포맷을 진행할까요? (기존 데이터는 삭제됩니다)"

  log_info "RAID 10(${RAID_DEV}) 생성 중..."
  run_cmd mdadm --create "$RAID_DEV" --level=10 --raid-devices=4 --run "${selected_disks[@]}"

  log_info "XFS 파일시스템 포맷 및 마운트 포인트 생성..."
  run_cmd mkfs.xfs "$RAID_DEV"
  run_cmd mkdir -p "$MOUNT_POINT"

  if [[ "$DRY_RUN" == true ]]; then
    echo -e "${YELLOW}[DRY-RUN]${NC} save mdadm.conf, register UUID in /etc/fstab, mount -a"
    return 0
  fi

  local md_scan
  md_scan="$(mdadm --detail --scan)"
  if [[ -n "$md_scan" ]]; then
    touch /etc/mdadm.conf
    if ! grep -Fq "$RAID_DEV" /etc/mdadm.conf; then
      echo "$md_scan" | grep -F "$RAID_DEV" >> /etc/mdadm.conf
    fi
  fi

  local uuid
  uuid="$(blkid -s UUID -o value "$RAID_DEV")"
  [[ -n "$uuid" ]] || die "${RAID_DEV}의 UUID를 가져오지 못했습니다."

  if ! grep -Fq "UUID=${uuid}" /etc/fstab; then
    echo "UUID=${uuid} ${MOUNT_POINT} xfs defaults,noatime 0 0" >> /etc/fstab
  fi

  mount -a
  findmnt -n -o SOURCE,FSTYPE,TARGET --mountpoint "$MOUNT_POINT"
  log_ok "RAID 10 구성 및 ${MOUNT_POINT} 마운트 완료"
}

# ==============================================================================
# 메인 실행: VM 사전작업 -> DNS -> 3티어 -> 모니터링
# ==============================================================================
main() {
  log_info "Air Orca 온프레미스 통합 부트스트랩을 시작합니다."
  [[ "$DRY_RUN" == true ]] && log_warn "DRY-RUN 모드: 실제 시스템 변경 및 컨테이너 기동은 수행하지 않습니다."

  step_packages_and_docker
  step_network_and_forwarding
  step_firewall_and_docker_forward
  step_raid10_mount

  if [[ "$DRY_RUN" == true ]]; then
    echo ""
    log_ok "=== DRY-RUN 점검 완료 (컨테이너 기동은 건너뜀) ==="
    return 0
  fi

  echo ""
  log_info "=== [서비스 1/3] 사내 DNS (CoreDNS) 기동 ==="
  bash "$SCRIPT_DIR/onprem-DNS/setup-dns.sh"

  echo ""
  log_info "=== [서비스 2/3] 온프레미스 3티어 (DB → WAS → Web) 기동 ==="
  if [[ "$PREPARE" == true ]]; then
    bash "$SCRIPT_DIR/onprem-3tier/start.sh" --prepare
  else
    bash "$SCRIPT_DIR/onprem-3tier/start.sh"
  fi

  echo ""
  log_info "=== [서비스 3/3] 온프레미스 모니터링 (Grafana·Prometheus·Loki·Alloy) 기동 ==="
  bash "$SCRIPT_DIR/onprem-MT/run.sh" up

  echo ""
  log_ok "=== 온프레미스 전체 스택 기동이 완료되었습니다 ==="
  echo " - 직원 포털: http://staff.air-orca.internal"
  echo " - Grafana  : https://172.16.10.100:8443"
}

main "$@"
