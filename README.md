# Air Orca · 하이브리드 항공권 예약 시스템

## 목차

- [프로젝트 개요](#프로젝트-개요)
- [기술 스택](#기술-스택)
- [아키텍처](#아키텍처)
- [실행 화면](#실행-화면)
- [사전 준비](#사전-준비)
- [설치 및 배포](#설치-및-배포)
- [보안 구성](#보안-구성)
- [향후 개선 사항](#향후-개선-사항)
- [팀원 및 역할](#팀원-및-역할)
- [라이선스](#라이선스)

## 프로젝트 개요

제주항공의 국내·국제 노선을 모델로 고객의 항공권 예약과 공항 직원의 예약 조회를 지원하는 하이브리드 인프라 프로젝트입니다.

AWS에 고객용 예약 웹과 서버리스 API를 구축하고, 사내망에 직원 포털과 모니터링 환경을 구성합니다. AWS 연결이 끊겨도 직원이 마지막으로 동기화된 예약을 조회할 수 있도록 Aurora와 사내 MySQL을 연결하는 구조로 설계합니다.

- **고객 웹 (AWS)**: CloudFront와 S3로 예약 화면을 제공합니다. 로그인 전에는 항공편을 검색하고, 좌석 선택부터 Cognito로 인증합니다.
- **예약 API (AWS)**: API Gateway와 Lambda로 조회·예약·모의 결제 요청을 받습니다. 예약 요청은 SQS FIFO로 전달하고 워커가 처리하도록 설계합니다.
- **메인 DB (AWS)**: RDS Proxy를 통해 Aurora MySQL에 접근합니다. 서로 다른 가용 영역에 Writer와 Reader를 배치합니다.
- **직원 포털 (온프레미스)**: Nginx와 Flask 기반 WAS가 사내 MySQL에서 6자리 예약번호(PNR)로 승객·여정·좌석을 조회합니다.
- **모니터링 (온프레미스)**: Grafana에서 CloudWatch의 AWS 지표, Prometheus의 사내 VM·DB 지표, Loki의 컨테이너 로그를 조회합니다.

### 주요 특징

- **고객 예약**: 김포–제주, 인천–도쿄 나리타, 인천–오사카 간사이 3개 노선의 검색·좌석 선택·모의 결제 화면 구성
- **동시 예약**: FIFO 큐를 통한 예약 접수와 워커 처리 분리, DB 고유 제약을 통한 동일 좌석의 중복 배정 방지
- **사내 조회**: AWS 장애 시 마지막 동기화 시점의 예약을 확인하기 위한 MySQL 비동기 복제 설계
- **통합 모니터링**: IT팀 전용 Grafana에서 예약 큐 적체, VM 자원 사용량, DB 복제 지연 확인
- **인프라 자동화**: Terraform으로 AWS 리소스 정의, Docker Compose로 사내 서비스 기동 자동화

## 기술 스택

- [![AWS](https://img.shields.io/badge/AWS-232F3E?style=for-the-badge)](https://aws.amazon.com/)
- [![Terraform](https://img.shields.io/badge/Terraform-844FBA?logo=terraform&logoColor=white)](https://developer.hashicorp.com/terraform)
- [![Docker Compose](https://img.shields.io/badge/Docker_Compose-2496ED?logo=docker&logoColor=white)](https://docs.docker.com/compose/)
- [![Lambda](https://img.shields.io/badge/Lambda-97521A)](https://aws.amazon.com/lambda/)
- [![SQS FIFO](https://img.shields.io/badge/SQS_FIFO-97521A)](https://aws.amazon.com/sqs/)
- [![Aurora MySQL](https://img.shields.io/badge/Aurora_MySQL-345C85)](https://aws.amazon.com/rds/aurora/)
- [![Nginx](https://img.shields.io/badge/Nginx-00843D?logo=nginx&logoColor=white)](https://nginx.org/en/)
- [![MySQL 8.0](https://img.shields.io/badge/MySQL_8.0-336791?logo=mysql&logoColor=white)](https://dev.mysql.com/doc/refman/8.0/en/)
- [![Grafana](https://img.shields.io/badge/Grafana-924400?logo=grafana&logoColor=white)](https://grafana.com/oss/grafana/)

<details>
<summary>세부 구성 기술</summary>

- [![Route 53](https://img.shields.io/badge/Route_53-6941A5)](https://aws.amazon.com/route53/)
- [![CloudFront](https://img.shields.io/badge/CloudFront-6941A5)](https://aws.amazon.com/cloudfront/)
- [![S3](https://img.shields.io/badge/S3-6941A5)](https://aws.amazon.com/s3/)
- [![Cognito](https://img.shields.io/badge/Cognito-6941A5)](https://aws.amazon.com/cognito/)
- [![ACM](https://img.shields.io/badge/ACM-6941A5)](https://aws.amazon.com/certificate-manager/)
- [![AWS WAF](https://img.shields.io/badge/AWS_WAF-6941A5)](https://aws.amazon.com/waf/)
- [![API Gateway](https://img.shields.io/badge/API_Gateway-97521A)](https://aws.amazon.com/api-gateway/)
- [![Java 21](https://img.shields.io/badge/Java_21-97521A)](https://docs.aws.amazon.com/lambda/latest/dg/lambda-java.html)
- [![DLQ](https://img.shields.io/badge/DLQ-97521A)](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-dead-letter-queues.html)
- [![VPC](https://img.shields.io/badge/VPC-345C85)](https://aws.amazon.com/vpc/)
- [![Site-to-Site VPN](https://img.shields.io/badge/Site--to--Site_VPN-345C85)](https://aws.amazon.com/vpn/site-to-site-vpn/)
- [![RDS Proxy](https://img.shields.io/badge/RDS_Proxy-345C85)](https://aws.amazon.com/rds/proxy/)
- [![Secrets Manager](https://img.shields.io/badge/Secrets_Manager-345C85)](https://aws.amazon.com/secrets-manager/)
- [![Rocky Linux](https://img.shields.io/badge/Rocky_Linux-107458?logo=rockylinux&logoColor=white)](https://rockylinux.org/)
- [![CoreDNS](https://img.shields.io/badge/CoreDNS-185C91?logo=coredns&logoColor=white)](https://coredns.io/)
- [![Flask](https://img.shields.io/badge/Flask-262626?logo=flask&logoColor=white)](https://flask.palletsprojects.com/)
- [![Gunicorn](https://img.shields.io/badge/Gunicorn-386B3D?logo=gunicorn&logoColor=white)](https://gunicorn.org/)
- [![CloudWatch](https://img.shields.io/badge/CloudWatch-934831)](https://aws.amazon.com/cloudwatch/)
- [![Prometheus](https://img.shields.io/badge/Prometheus-AE382A?logo=prometheus&logoColor=white)](https://prometheus.io/)
- [![Node Exporter](https://img.shields.io/badge/Node_Exporter-8B382C?logo=prometheus&logoColor=white)](https://github.com/prometheus/node_exporter)
- [![MySQL Exporter](https://img.shields.io/badge/MySQL_Exporter-8B382C?logo=prometheus&logoColor=white)](https://github.com/prometheus/mysqld_exporter)
- [![Alloy](https://img.shields.io/badge/Alloy-66449A?logo=grafana&logoColor=white)](https://grafana.com/docs/alloy/latest/)
- [![Loki](https://img.shields.io/badge/Loki-795124?logo=grafana&logoColor=white)](https://grafana.com/oss/loki/)

</details>

## 아키텍처

```mermaid
flowchart TB
    Customer([고객]) --> Edge
    Staff([임직원]) --> Portal
    IT([IT팀]) --> Grafana
    subgraph AWS["AWS 클라우드"]
        Edge["CloudFront"] --> Web["S3 고객 웹"]
        Edge --> API["API Gateway · Lambda"]
        API -->|조회| DB[("Aurora MySQL")]
        API -->|예약 접수| Queue["SQS FIFO · 워커 Lambda"]
        Queue -->|예약 확정| DB
        CW["CloudWatch"]
    end
    subgraph VM["온프레미스 VM"]
        Portal["직원 웹 · WAS"] -->|예약 조회| Replica[("MySQL 복제본")]
        Grafana["Grafana"]
    end
    DB -.->|VPN 복제 설계| Replica
    CW -.->|AWS 지표| Grafana
```

- **고객 요청**: CloudFront에서 정적 웹은 S3로, 예약 API 요청은 API Gateway로 전달
- **예약 처리**: 접수 Lambda → SQS FIFO → 워커 Lambda → RDS Proxy → Aurora Writer 순으로 처리하도록 설계, 반복 실패 건은 DLQ로 이동
- **사내 조회**: Aurora 변경분을 Site-to-Site VPN을 통해 사내 MySQL로 복제하는 구조. 현재 직원 WAS는 사내 MySQL 조회로 구성. VPN 복제는 연동 검증 대상이며, AWS 조회와 장애 시 자동 전환은 추가 구현 대상
- **모니터링**: IT팀 관리망 → 관리용 Nginx → Grafana 경로로 AWS와 사내 시스템의 지표·로그 조회

## 실행 화면

- **고객 예약 웹**: 항공편 검색, 좌석 선택, 모의 결제 화면
  <!-- ![고객 항공편 검색 및 좌석 선택](./documentation/customer-booking.png) -->
- **직원 포털**: 사내 도메인 `http://staff.air-orca.internal`에서 로그인 후 PNR로 예약 상세 조회
  <!-- ![직원 포털 예약 조회](./documentation/staff-lookup.png) -->
- **IT팀 Grafana**: 관리망에서 `https://172.16.10.100:8443` 접속 후 VM 자원·DB 복제 상태 확인
  <!-- ![Grafana VM 및 DB 복제 대시보드](./documentation/monitoring.png) -->

## 사전 준비

### 필수 설치 항목

- Git
- Docker Engine (Compose 플러그인 포함)
- Terraform (DB 모듈 기준 1.11 이상, 2.0 미만)
- AWS CLI

### 사전 발급 및 설정

- **AWS 인증**: 배포용 IAM 권한 준비 및 AWS CLI 프로필 설정. 기본 리전은 서울(`ap-northeast-2`), CloudFront용 WAF·ACM은 버지니아 북부(`us-east-1`) 사용
- **도메인·VPN**: 사용자 지정 도메인 사용 시 Route 53 퍼블릭 호스팅 영역 준비. 사내 복제 연동 시 VPN 장비의 공인 IPv4 주소 준비
- **사내 VM**: Rocky Linux 10, sudo 권한, OS 디스크와 별도의 RAID 10용 빈 디스크 4개 준비
- **사내망**: 서버 `172.16.10.100`, DNS `172.16.10.53`, 직원 대역 `172.16.30.0/24`, IT팀 대역 `172.16.20.0/24` 설정
- **환경 변수·시크릿**: DNS·DB·WAS·모니터링 폴더의 `.env.example`과 DB·WAS의 `.secrets.example/` 확인. 모니터링은 `IT_TEAM_ALLOWED_CIDR`와 Grafana 관리자 비밀번호 설정

## 설치 및 배포

1. **저장소 복제**

   ```bash
   git clone https://github.com/hynwkm/air-orca-cloud.git
   cd air-orca-cloud
   ```

2. **사내 VM 준비** — Rocky Linux VM에서 대상 NIC와 빈 디스크 4개 확인. 실제 실행 시 선택한 디스크를 RAID 10으로 구성하고 XFS로 포맷

   ```bash
   sudo bash infra/onprem/server_setting.sh --dry-run
   # 디스크 확인 후 실제 적용
   sudo bash infra/onprem/server_setting.sh
   findmnt --mountpoint /srv/mysql-data
   ```

3. **사내 DNS·직원 포털 기동** — DB → WAS → Web 순서로 기동. 최초 실행 시 직원 계정 비밀번호 설정

   ```bash
   sudo bash infra/onprem/onprem-DNS/setup-dns.sh
   sudo bash infra/onprem/onprem-3tier/start.sh
   ```

4. **모니터링 기동** — 3티어에서 생성한 Docker 네트워크와 DB 모니터링 계정을 사용해 Grafana 및 수집기 기동

   ```bash
   sudo bash infra/onprem/onprem-MT/run.sh init
   sudo bash infra/onprem/onprem-MT/run.sh up
   sudo bash infra/onprem/onprem-MT/run.sh status
   ```

5. **직원 PC에서 접속 확인** — 사내 DNS 응답 `172.16.10.100` 및 웹 상태 응답 `OK` 확인

   ```bash
   nslookup staff.air-orca.internal 172.16.10.53
   curl -fsS http://staff.air-orca.internal/health
   ```

6. **AWS 구성 검증** — [빌드 안내](app/db-init/README.md)에 따라 Lambda 패키지와 공통 레이어를 준비한다. 예약 처리와 만료 정리는 같은 `process-reservation.jar`를 사용한다.

   ```bash
   bash scripts/build.sh
   terraform -chdir=infra/aws init -backend=false
   terraform -chdir=infra/aws validate
   ```

7. **AWS 배포** — 프로젝트의 S3 백엔드를 초기화한 후 변경 계획을 검토한다. 기존 DB에서는 초기화 함수가 계정 권한을 다시 설정하므로 일시적으로 요청이 실패할 수 있다.

   ```bash
   terraform -chdir=infra/aws plan -out=air-orca.tfplan
   terraform -chdir=infra/aws apply air-orca.tfplan
   ```

## 보안 구성

- **네트워크 격리**: AWS 애플리케이션·DB 서브넷 분리, 관리용 Nginx의 Grafana 접근을 IT팀 대역으로 제한
- **고객 인증**: Cognito 기반 예약·결제 API 인증. 고객 화면은 좌석 선택 단계에서 로그인 요청
- **엣지 보안**: CloudFront HTTPS 적용, OAC를 통한 비공개 S3 원본 접근, WAF Count 모드로 탐지 건수 확인
- **DB 권한**: 직원 WAS는 `web_reader`, 모니터링은 `db_monitor` 계정 사용. 사내 MySQL 초기 적재 후 서버 읽기 전용 설정 전환 필요
- **시크릿 관리**: AWS DB 자격 증명은 Secrets Manager로 관리하고, 사내 DB 비밀번호와 직원 비밀번호 해시는 컨테이너 시크릿 파일로 분리

## 향후 개선 사항

### 1. 예약 처리 검증

- **고객 API**: 웹과 API Gateway의 검색 파라미터·결제 본문·예약 결과 조회 경로 통일
- **중복 예약**: 두 계정의 동일 좌석 동시 결제와 동일 요청 재전송 시 한 건만 확정되는지 검증

### 2. 복제 및 장애 전환

- **DB 복제**: 최초 데이터 적재 후 VPN을 통한 Aurora binlog 단방향 복제 구축
- **직원 포털**: 평시 AWS 조회와 연결 장애 시 사내 MySQL 조회로 전환하는 기능 구현

### 3. 통합 모니터링

- **대시보드**: AWS 예약 큐·DLQ와 사내 DB 복제 지연을 함께 확인하는 대시보드 구축
- **알람**: 실제 시연 결과를 기준으로 복제 중단·지연 임계값과 대응 절차 관리

## 팀원 및 역할

| 담당                        | 역할 | 이름  | link                                 |
|---------------------------|----|-----|--------------------------------------|
| 프로젝트 총괄·보안·모니터링·QA        | 팀장 | 박현태 | <hosiyori@gmail.com>                 |
| 고객 웹·엣지·AWS 네트워크          | 팀원 | 박승현 | -                                    |
| 서버리스 API·예약·모의 결제         | 팀원 | 김현우 | [@hynwkm](https://github.com/hynwkm) |
| Aurora·RDS Proxy·DB 장애 전환 | 팀원 | 풍기훈 | -                                    |
| 사내 직원 포털·MySQL 복제         | 팀원 | 김지영 | -                                    |

## 라이선스

라이선스 미지정.
