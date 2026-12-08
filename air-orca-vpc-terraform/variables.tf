# 리소스 이름에 사용할 프로젝트 식별자.
variable "project_name" {
  type    = string
  default = "airline"
}

# VPC를 생성할 AWS 리전.
variable "aws_region" {
  type    = string
  default = "ap-northeast-2"
}

# 온프레미스 및 다른 VPC와 겹치지 않아야 하는 주소 범위.
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

# 두 가용 영역에 각각 배치할 서브넷의 주소 범위.
variable "subnet_layout" {
  type = map(object({
    az       = string
    app_cidr = string
    db_cidr  = string
  }))
  default = {
    a = {
      az       = "ap-northeast-2a"
      app_cidr = "10.0.10.0/24"
      db_cidr  = "10.0.20.0/24"
    }
    c = {
      az       = "ap-northeast-2c"
      app_cidr = "10.0.11.0/24"
      db_cidr  = "10.0.21.0/24"
    }
  }
  validation {
    condition     = length(var.subnet_layout) == 2 && contains(keys(var.subnet_layout), "a") && contains(keys(var.subnet_layout), "c") && length(distinct([for s in values(var.subnet_layout) : s.az])) == 2
    error_message = "a와 c 키에 서로 다른 가용 영역을 지정해야 합니다."
  }
}

# DB 담당자가 서브넷 그룹을 직접 만드는 경우 중복 생성을 피한다.
variable "create_db_subnet_group" {
  type    = bool
  default = false
}

# 실제 함수가 호출하는 AWS API만 선택한다. 인터페이스 엔드포인트는 유료이다.
variable "interface_endpoints" {
  type    = set(string)
  default = []
  validation {
    condition     = alltrue([for service in var.interface_endpoints : contains(["secretsmanager", "sqs", "logs"], service)])
    error_message = "secretsmanager, sqs, logs 중 필요한 서비스만 지정하세요."
  }
}

# VPN 담당자와 공인 IP, 라우팅 방식, 비용을 확인한 뒤 활성화한다.
variable "enable_vpn" {
  type    = bool
  default = false
}

variable "customer_gateway_public_ip" {
  type    = string
  default = ""
}

# 그림의 대표 VM 172.16.10.100을 복제 출발지로 가정한다. 실제 소스 IP가 다르면 수정한다.
variable "onprem_replication_cidrs" {
  type    = set(string)
  default = ["172.16.10.100/32"]
  validation {
    condition     = length(var.onprem_replication_cidrs) > 0 && alltrue([for cidr in var.onprem_replication_cidrs : can(cidrnetmask(cidr)) && cidr != "0.0.0.0/0"])
    error_message = "복제 서버의 IPv4 CIDR을 입력하세요. 전체 인터넷 CIDR은 허용하지 않습니다."
  }
}
