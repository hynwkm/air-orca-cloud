
variable "project_name" {
  type    = string
  default = "air-orca"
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

variable "availability_zone_count" {
  description = "Number of Availability Zones"
  type        = number
  default     = 2
}

# DB 모듈로 전달할 관리자 암호. 상태 파일에 저장하지 않는다.
variable "db_password" {
  description = "Aurora 관리자 암호"
  type        = string
  sensitive   = true
  ephemeral   = true

  validation {
    condition     = !can(regex("[[:cntrl:]]", var.db_password))
    error_message = "Database password must not contain control characters."
  }
}

variable "db_replication_host" {
  description = "Replica source IPv4 as seen by Aurora over VPN; adjust if NAT is used"
  type        = string
  default     = "172.16.10.100"
}

# 도메인 설정
variable "domain_name" {
  description = "웹 서비스 도메인"
  type        = string
}

# Lambda 설정
variable "lambda_runtime" {
  description = "Lambda runtime"
  type        = string
  default     = "java21"
}

# Site-to-Site VPN 설정
variable "enable_vpn" {
  description = "Whether to enable Site-to-Site VPN"
  type        = bool
  default     = false
}

variable "customer_gateway_public_ip" {
  description = "Public IPv4 address of the on-premises VPN device"
  type        = string
  default     = ""
}

variable "onprem_replication_cidrs" {
  description = "On-premises CIDR blocks allowed to access the database"
  type        = list(string)
  default     = []
}
