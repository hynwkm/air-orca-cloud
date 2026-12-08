# Air Orca / WHALE AIR - 하이브리드 예약 서비스 VPC

2026.12.04 흐름도 기준의 네트워크 Terraform. 기존 Edge Terraform과 별도 루트/State를 사용한다. 기존 private-only VPC의 리소스 주소와 기본 CIDR 및 AZ를 보존한다.

## 1. 기본 생성 리소스

| 항목                              | 설정                                  |
|---------------------------------|-------------------------------------|
| VPC                             | 10.0.0.0/16, 서울 리전, DNS 활성화         |
| Private WAS A/C                 | 10.0.10.0/24, 10.0.20.0/24          |
| Private DB A/C                  | 10.0.30.0/24, 10.0.40.0/24          |
| Route table / association       | 각각 4개, 기본 local 경로                  |
| SG                              | Lambda, RDS Proxy, Aurora, Endpoint |
| SG rules                        | 6개, TCP 3306 및 443, SG 참조           |
| Public Subnet / IGW / NAT / EIP | 생성하지 않음                             |

그림의 AZ A/B는 논리적으로 두 AZ를 나타낸 것으로 보고 기존 실제 AZ ap-northeast-2a/2c를 유지한다. AZ 이름과 CIDR을 변경하면 기존 서브넷 교체가 발생할 수 있다. 그림에서 AWS CIDR은 제공되지 않아 기존 값 유지. 기본 plan은 신규 환경 기준 23개 리소스(선택 기능 제외)이며 AWS가 자동 생성하는 기본 리소스는 제외한다.

## 2. 담당자별 연결

- 조회 Lambda(항공편, 좌석, 예약 결과) 및 워커 Lambda(더미 결제 처리, 예약 확정): `private_app_subnet_ids`, `lambda_security_group_id` 사용. DB 연결은 RDS Proxy DNS 주소:3306. Lambda 실행 역할의 VPC ENI 권한은 Lambda 담당자가 설정한다.
- 접수 Lambda: SQS FIFO 전송만 한다면 VPC에 연결하지 않는다. API Gateway, Cognito, SQS, DLQ, CloudFront, S3, CloudWatch는 서브넷에 배치하지 않는다. Lambda의 SQS 이벤트 소스 매핑 및 표준 로그 출력만을 위해 별도 Endpoint를 만들 필요는 없다.
- RDS Proxy: `private_db_subnet_ids`, `rds_proxy_security_group_id`. 일반 읽기/쓰기 endpoint와 읽기 전용 endpoint 구성은 DB 담당자 소관이다.
- Aurora Writer / Reader: `private_db_subnet_ids`, `aurora_security_group_id`. DB subnet group은 두 AZ에 배치한다. DB 담당자가 이미 생성하면 이 코드의 create_db_subnet_group은 false 유지. Aurora 클러스터 및 장애 조치 설정은 이 파일이 생성하지 않는다.
- Lambda가 Secrets Manager 등 AWS API를 직접 호출하는 경우 terraform.tfvars의 interface_endpoints에 필요한 서비스 추가. 예: ["secretsmanager"]. VPC 연결 Lambda가 직접 SQS를 호출하면 "sqs" 추가. 직접 CloudWatch Logs API를 호출하면 "logs" 검토. Private DNS 및 Endpoint SG(443)를 사용. IAM 권한은 별도 필요. 인터페이스 Endpoint는 각 AZ마다 요금 발생.

## 3. 온프레미스 복제 (Site-to-Site VPN + TLS)

그림의 온프레미스 대표 VM 172.16.10.100을 복제 연결 출발지로 가정했다. 직원 PC 172.16.30.0/24 및 IT PC 172.16.20.0/24는 복제 권한에 포함하지 않는다. 실제 MySQL replica 소스 IP나 NAT 후 주소가 다르면 onprem_replication_cidrs 수정. 172.16.10.100은 내부 IP로 Customer Gateway 공인 IP가 아니다.

1. VPN 담당자와 실제 공인 IPv4, IPsec 장비, 정적/BGP 라우팅, 기존 VPN 여부 확인. 본 코드는 VGW 기반 정적 라우팅을 선택했다. 기존 VPN이 있으면 중복 생성하지 않고 담당자와 기존 리소스/경로를 연동한다.
2. 신규 VPN인 경우 terraform.tfvars의 enable_vpn=true와 customer_gateway_public_ip에 실제 공인 IPv4 입력. VPN 연결 및 공인 IP 요금이 발생할 수 있다.
3. AWS 측 VGW/CGW/VPN 및 정적 경로를 생성하고 DB Route Table 2개에만 경로를 전파한다. 온프레미스 장비의 두 IPsec 터널, AWS VPC 대역에 대한 리턴 경로, 방화벽을 설정한다. 실제 VPN 연결이 UP인지 확인한다. VPN 장비 설정/사전 공유 키는 AWS 콘솔에서 안전하게 받으며 Terraform State에 민감 정보가 포함될 수 있으므로 접근 제한한다.
4. 온프레미스 replica에서 Aurora Writer의 직접 DNS endpoint:3306으로 연결하여 binlog를 읽는다. RDS Proxy는 복제 경로로 사용하지 않는다. Aurora의 binlog, 복제 계정, 초기 동기화 및 TLS 설정은 DB/온프레미스 담당자가 설정한다. DNS 해석 실패 시 사내 DNS와 AWS Resolver 설계를 별도 협의한다. VPN이 DOWN이면 실시간 복제는 중단되며 마지막 반영된 데이터로 비상 조회한다.
5. 온프레미스 Grafana의 CloudWatch 조회는 AWS API HTTPS 443 및 IAM을 사용하며 이 코드에 공개 443 인바운드 규칙을 추가하지 않는다.

## 4. 실행

기존 VPC가 있다면 기존 루트와 State를 유지하고 새 .tf 파일을 반영한다. 기존 public/NAT 버전에서 이전하는 경우 남아 있는 nat.tf를 제거하고 plan의 삭제 대상 및 연결 리소스를 확인한다. 새 폴더에서 기존 State 없이 apply하면 별도 VPC가 생성된다.

```powershell
terraform init
terraform fmt -recursive
terraform validate
terraform plan
terraform apply
terraform output -json network_config
terraform output -json security_group_ids
```

plan 확인 후 apply한다. 다른 팀원 AWS 계정에서 동일 코드를 실행하면 그 계정에 별도 VPC가 생성된다. 같은 VPC를 사용하는 Lambda/DB는 계정과 리전을 일치시키고 outputs를 공유한다(공유 VPC 등 별도 구성 제외). State, 자격 증명 및 VPN 비밀은 Git에 올리지 않는다.

## 5. 검증 범위

ZIP 및 파일 구성 검사. 실제 Terraform CLI validate, AWS plan/apply, VPN 터널 및 DB 통신은 실행 환경에서 검증해야 한다. VPN/Endpoint/DB subnet group은 선택 기능이며 기본 비활성화 상태이다.
