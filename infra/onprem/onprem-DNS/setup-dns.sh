#!/usr/bin/env bash
# ==============================================================================
# Air Orca 온프레미스 DNS 초기 설정 및 실행 스크립트 (Rocky Linux 10 VM용)
# - 멱등성 보장: 여러 번 실행해도 중복 IP 추가나 기존 .env 덮어쓰기 없이 안전하게 동작
# - 사용법: sudo bash setup-dns.sh
# ==============================================================================
set -euo pipefail

# '. setup-dns.sh'(source)로 실행하면 exit 시 SSH 세션이 끊기므로 차단
if [ "${BASH_SOURCE[0]}" != "${0}" ]; then
	echo "[오류] '. setup-dns.sh' 대신 'sudo bash setup-dns.sh'로 실행하세요."
	set +euo pipefail
	return 1
fi

# 스크립트가 있는 DNS 디렉토리로 이동
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

VM_MAIN_IP="172.16.10.100"
DNS_IP="172.16.10.53"
DNS_CIDR="${DNS_IP}/24"

# root 권한 확인
if [ "$(id -u)" -ne 0 ]; then
	echo "[오류] root 권한이 필요합니다. 'sudo bash setup-dns.sh'로 실행하세요."
	exit 1
fi

# 1. VM 기본 IP(172.16.10.100)가 올라간 네트워크 인터페이스에 보조 IP(172.16.10.53) 추가
IFACE=$(ip -o -4 addr show | awk -v ip="$VM_MAIN_IP" '$4 ~ "^"ip"/" {print $2; exit}')
if [ -z "$IFACE" ]; then
	echo "[오류] ${VM_MAIN_IP} 이 할당된 네트워크 인터페이스를 찾을 수 없습니다."
	exit 1
fi

if ip -o -4 addr show dev "$IFACE" | grep -q "${DNS_IP}/"; then
	echo "[확인] ${IFACE} 에 ${DNS_IP} 가 이미 설정되어 있습니다."
else
	CON_NAME=$(nmcli -t -f NAME,DEVICE connection show --active | awk -F: -v dev="$IFACE" '$2==dev {print $1; exit}')
	if [ -z "$CON_NAME" ]; then
		echo "[오류] ${IFACE} 에 연결된 NetworkManager 프로필을 찾을 수 없습니다."
		exit 1
	fi
	echo "[적용] ${CON_NAME}(${IFACE}) 에 보조 IP ${DNS_CIDR} 추가 중..."
	nmcli connection modify "$CON_NAME" +ipv4.addresses "$DNS_CIDR"
	nmcli connection up "$CON_NAME"
fi

# 2. 방화벽 53번 포트(TCP/UDP) 허용
if systemctl is-active --quiet firewalld; then
	if firewall-cmd --quiet --query-service=dns; then
		echo "[확인] 방화벽에 dns 서비스가 이미 허용되어 있습니다."
	else
		echo "[적용] 방화벽에 dns 서비스(53/tcp, 53/udp) 허용 중..."
		firewall-cmd --permanent --add-service=dns
		firewall-cmd --reload
	fi
else
	echo "[안내] firewalld가 비활성 상태라 방화벽 설정을 건너뜁니다."
fi

# 3. .env 파일 준비 (이미 있으면 덮어쓰지 않음)
if [ ! -f .env ]; then
	if [ ! -f .env.example ]; then
		echo "[오류] .env 및 .env.example 파일이 없습니다."
		exit 1
	fi
	cp .env.example .env
	echo "[생성] .env.example -> .env 복사 완료"
else
	echo "[확인] 기존 .env 파일을 유지합니다."
fi

# 4. Docker Compose 문법 검사 및 컨테이너 실행
echo "[실행] CoreDNS 컨테이너 기동 중..."
docker compose config --quiet
docker compose up -d
docker compose ps

# 5. 사내망 / 외부망 DNS 응답 테스트
if command -v dig >/dev/null 2>&1; then
	echo "[테스트] 사내 도메인(staff.air-orca.internal): $(dig @"$DNS_IP" staff.air-orca.internal +short | tr '\n' ' ')"
	echo "[테스트] 외부 도메인(google.com): $(dig @"$DNS_IP" google.com +short | head -n 1)"
else
	echo "[안내] dig 명령어가 없어 응답 테스트를 건너뜁니다. (설치: dnf install -y bind-utils)"
fi

# 6. 사용 완료된 예시 파일 삭제 (멱등성 보장: .env 존재 시에만 삭제)
if [ -f .env ] && [ -f .env.example ]; then
	rm -f -- .env.example
	echo "[정리] .env.example 삭제 완료"
fi
