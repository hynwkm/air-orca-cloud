# Air Orca 온프레미스 통합 모니터링 Docker Compose

Notion `[Final Project]`의 **인프라팀 모니터링 연결도** 및 **설계 가이드(10~13쪽)** 기준으로 구성한 Rocky Linux 10 단일 VM용 7개 컨테이너 스택입니다.

## 구성 컨테이너 (7종)

| 서비스               | 컨테이너명                       | 역할                                                          | 포트                 |
|-------------------|-----------------------------|-------------------------------------------------------------|--------------------|
| `nginx`           | `air-orca-monitoring-nginx` | IT팀 허용 대역(`192.168.20.0/24`) 접근 제어 및 TLS 종단                 | 호스트 `8443` → `443` |
| `grafana`         | `air-orca-grafana`          | Prometheus·Loki·CloudWatch 통합 조회 및 사내 MySQL heartbeat 직접 조회 | 내부 `3000`          |
| `prometheus`      | `air-orca-prometheus`       | VM·DB 복제 지표 수집 및 임계값 알람 규칙 평가                               | 내부 `9090`          |
| `loki`            | `air-orca-loki`             | 온프레미스 컨테이너 로그 저장 (TSDB v13, 7일 보관)                          | 내부 `3100`          |
| `node-exporter`   | `air-orca-node-exporter`    | Rocky Linux 호스트 CPU·메모리·디스크·RAID I/O 수집                     | 내부 `9100`          |
| `mysqld-exporter` | `air-orca-mysqld-exporter`  | 사내 읽기 전용 DB(`mysql-replica:3306`) 복제 상태·지연 수집               | 내부 `9104`          |
| `alloy`           | `air-orca-alloy`            | Docker 소켓을 통해 직원용 Nginx·WAS·MySQL 로그 수집 후 Loki 전송           | 내부 `12345`         |

## DB 담당자와 맞출 값

| 항목                    | 이 구성에서 사용하는 값                                                                    |
|-----------------------|----------------------------------------------------------------------------------|
| 같은 VM의 외부 Docker 네트워크 | DB Compose가 생성하는 `db-network`                                                    |
| MySQL 접속 주소와 스키마      | `mysql-replica:3306` / `airline`                                                 |
| 모니터링 전용 계정            | DB 예시의 `db_auditor`. 실제 생성한 이름과 비밀번호를 `.env`에 한 번 입력하면 Grafana와 Exporter가 공유합니다. |
| Exporter 권한           | `REPLICATION CLIENT ON *.*`. 전역 상태·전역 변수·복제 상태를 수집합니다.                           |
| Grafana SQL 권한        | 대시보드에는 `SELECT ON airline.replication_heartbeat`가 필요합니다.                         |
| 관리자 화면                | IT팀 허용 대역에서 VM의 HTTPS 포트로 접속한 후 Grafana 계정으로 로그인합니다.                             |

DB Compose를 먼저 기동하고 실제 복제본에 전용 계정이 존재하는지 확인하세요. DB 폴더의 `01-create-user.sh`는 빈 데이터 디렉터리를 초기화할 때 실행됩니다. 기존 VM은 DB 담당자가 실제 계정·권한을 확인해야 합니다. 신규 VM은 계정과 스키마를 초기화한 뒤 읽기 전용 상태와 AWS 원본 복제 채널을 확인하세요. DB 관리 세션에서 다음을 조회할 수 있습니다.

```sql
SHOW REPLICA STATUS\G
SELECT @@global.read_only, @@global.super_read_only;
```

복제를 구성한 뒤 I/O·SQL 스레드는 모두 `Yes`, 운영 복제본의 두 읽기 전용 값은 모두 `1`이 기준입니다. 데이터 시각을 시연하려면 AWS 원본에서 `replication_heartbeat`의 경로별 순번과 UTC 시각을 주기적으로 갱신해야 합니다.

## Rocky Linux VM에서 실행

모니터링 폴더에서 아래 명령을 실행합니다. 기존 설치는 현재 `.env`에 예제의 `MONITORING_DB_*` 값을 추가하세요. 이전에 Exporter용 `.my.cnf`를 사용했다면 그 계정 정보를 옮기면 됩니다.

```bash
cd air-orca-cloud-onprem-monitoring
test -f .env || (umask 077 && cp .env.example .env)
chmod 600 .env
vi .env
```

- `GRAFANA_ADMIN_PASSWORD`는 Grafana 관리자 초기 비밀번호, `MONITORING_DB_PASSWORD`는 DB 담당자가 발급한 전용 계정의 비밀번호입니다. 실제 값은 VM의 `.env`에만 입력합니다. Compose에서 문자 그대로 사용할 비밀번호는 작은따옴표로 감쌀 수 있습니다.
- `MONITORING_HOST_IP`에 VM의 IPv4 주소를 따옴표 없이 입력하세요. 인증서와 Grafana 기본 URL이 이 값을 사용합니다. 기존 `GRAFANA_ROOT_URL`이 있다면 실제 IP·포트와 일치시켜 주세요.
- AWS 지표를 함께 보려면 기존 CloudWatch 자격 증명과 필요한 경우 `AWS_GRAFANA_ROLE_ARN`을 설정합니다.

```bash
docker network inspect db-network --format '{{.Name}}'
bash scripts/gen-self-signed-cert.sh
docker compose config --quiet
docker compose up -d
docker compose ps
```

인증서 생성은 최초 설치 또는 접속 IP 변경 시 실행합니다. 기본 접속 주소는 `https://192.168.10.10:8443`입니다. Rocky 방화벽을 사용 중이면 관리망에서 해당 HTTPS 포트 접근을 허용하세요. DB와 Grafana는 Docker 네트워크에서 통신합니다.

## 대시보드와 장애 확인

Grafana에서 **Dashboards → Air Orca → 온프레미스 DB 복제 상태**를 엽니다. 기본 URL 기준 경로는 `/d/orca-onprem-db`입니다.

| 확인할 경로                | 정상 확인 방법                                                                                   | 값이 없거나 비정상일 때                                                           |
|-----------------------|--------------------------------------------------------------------------------------------|-------------------------------------------------------------------------|
| Prometheus → Exporter | **Exporter 응답**이 정상. Explore에서 `up{job="onprem-mysql"}`이 `1`                               | Exporter 컨테이너 및 Prometheus 수집 대상을 확인합니다.                                |
| Exporter → MySQL      | **MySQL 접속**이 정상. `mysql_up{job="onprem-mysql"}`이 `1`                                      | DB 상태, 네트워크와 전용 계정 정보를 확인합니다.                                           |
| AWS 원본 → 복제본          | I/O·SQL 스레드 모두 정상. 지연 그래프의 단위는 초                                                           | DB 접속이 정상인데 지표가 없으면 복제 채널과 `REPLICATION CLIENT` 권한을 확인합니다.              |
| Grafana → MySQL       | **Connections → Data sources → MySQL (On-Premises)**에서 연결을 테스트하고 대시보드의 heartbeat 표를 조회합니다. | SQL 오류는 계정·테이블 권한·스키마를 확인합니다. 쿼리는 성공하고 표가 비어 있으면 원본의 기록 및 복제 여부를 확인합니다. |

heartbeat 표의 **마지막 갱신 후 경과 초**에는 원본의 기록 주기도 포함됩니다. MySQL이 보고하는 복제 지연은 별도 그래프에 표시합니다. 복제 스레드 비정상은 30초 지속 시 주의, 1분 지속 시 심각입니다. 복제 지연은 30초 초과 또는 60초 초과가 1분간 지속될 때 각각 주의 또는 심각입니다.

아래 명령은 실제 사용 중인 Prometheus 설정과 알람 규칙을 검사하고, 예시 시계열로 장애 구분 규칙을 테스트합니다.

```bash
docker compose exec -T prometheus /bin/promtool check config /etc/prometheus/prometheus.yml
docker compose exec -T prometheus /bin/promtool test rules /etc/prometheus/rules/tests/replication.yml
```
