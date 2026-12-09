# AWS 기본 리전
variable "aws_region" {
  type    = string
  default = "ap-northeast-2"
}

# 프로젝트 이름
variable "project_name" {
  type    = string
  default = "airline"
}

# VPC 네트워크 대역
variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}
# 웹 서비스에 사용할 도메인
variable "domain_name" {
  description = "웹 서비스 도메인"
  type        = string
  default     = ""
}

# 기존 Route 53 퍼블릭 호스팅 영역 ID
variable "hosted_zone_id" {
  description = "Route 53 호스팅 영역 ID"
  type        = string
  default     = ""
}

variable "lambda_runtime" {
  description = "value"
  default     = "value"
  type        = string
}
