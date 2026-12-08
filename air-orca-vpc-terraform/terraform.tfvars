# 프로젝트명 및 배포 리전.
project_name = "airline"
aws_region   = "ap-northeast-2"

# 온프레미스 네트워크와 중복되지 않는지 생성 전 확인한다.
vpc_cidr = "10.0.0.0/16"

# DB 담당자가 별도로 생성하지 않을 경우 true로 변경한다.
create_db_subnet_group = false

# 예: 조회/워커 Lambda가 Secrets Manager를 직접 호출한다면 ["secretsmanager"]
# VPC 연결 Lambda가 SQS API까지 직접 호출한다면 "sqs"도 추가한다.
interface_endpoints = []

# VPN 장비 공인 IP가 확인되기 전에는 false 유지. VPN 연결은 유료이다.
enable_vpn                 = false
customer_gateway_public_ip = ""
onprem_replication_cidrs   = ["172.16.10.100/32"]
