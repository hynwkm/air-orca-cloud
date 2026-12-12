# 프로젝트 기본 설정
variable "project_name" {
  type    = string
  default = "airline"
}

variable "environment" {
  description = "Infrastructure deployment environment"
  type        = string
  default     = "develop"
}

# AWS 설정
variable "aws_region" {
  type    = string
  default = "ap-northeast-2"
}

# VPC 네트워크 설정
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

# DB 모듈로 전달할 관리자 암호. 상태 파일에 저장하지 않는다.
variable "db_password" {
  description = "Aurora 관리자 암호"
  type        = string
  sensitive   = true
  ephemeral   = true
}

# site-to-site VPN 설정
variable "enable_vpn" {
  type    = bool
  default = true
}

# VPN 장비의 외부 공인 IPv4
variable "customer_gateway_public_ip" {
  type    = string
  default = ""
}

variable "onprem_replication_cidrs" {
  type    = set(string)
  default = ["172.16.10.100/32"]
}

# 도메인 설정
variable "domain_name" {
  description = "웹 서비스 도메인"
  type        = string
  default     = ""
}

variable "hosted_zone_id" {
  description = "Route 53 호스팅 영역 ID"
  type        = string
  default     = ""
}

# Lambda 설정
variable "lambda_runtime" {
  description = "Lambda runtime"
  type        = string
  default     = "java21"
}
