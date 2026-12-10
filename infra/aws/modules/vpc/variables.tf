# Root 설정: 프로젝트 이름
variable "project_name" {
  type = string
}

# Root 설정: VPC CIDR
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

# Root 설정: AZ 및 서브넷 CIDR 구성
variable "subnet_layout" {
  type = map(object({
    az       = string
    app_cidr = string
    db_cidr  = string
  }))
}

# Root 설정: 생성할 VPC Endpoint 서비스 선택
variable "interface_endpoints" {
  type    = set(string)
  default = []
}

# Root 설정: VPN 생성 여부
variable "enable_vpn" {
  type    = bool
  default = false
}

# Root 설정: 온프레미스 VPN 장비의 공인 IP
variable "customer_gateway_public_ip" {
  type    = string
  default = ""
}

# Root 설정: 온프레미스 복제 서버의 CIDR
variable "onprem_replication_cidrs" {
  type = set(string)
}
