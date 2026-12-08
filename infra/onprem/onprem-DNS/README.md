# Air Orca 온프레미스 DNS (CoreDNS)

VM(`172.16.10.100`)에서 DNS 서비스 IP `172.16.10.53`으로 사내망(`*.air-orca.internal`) 및 외부망 DNS 질의를 처리하는 Docker Compose 구성입니다.

## 적용 방법 (Rocky Linux 10 VM)

1. **VM에 `172.16.10.53` 보조 IP 추가** (`eth0`은 실제 NIC 이름으로 교체)
   ```bash
   sudo nmcli connection modify eth0 +ipv4.addresses 172.16.10.53/24
   sudo nmcli connection up eth0
   ```

2. **방화벽 53번 포트(TCP/UDP) 허용**
   ```bash
   sudo firewall-cmd --permanent --add-service=dns
   sudo firewall-cmd --reload
   ```

3. **컨테이너 실행**
   ```bash
   cp .env.example .env
   docker compose config --quiet
   docker compose up -d
   docker compose ps
   ```

4. **사내망 / 외부망 질의 테스트**
   ```bash
   dig @172.16.10.53 staff.air-orca.internal +short
   dig @172.16.10.53 google.com +short
   ```
