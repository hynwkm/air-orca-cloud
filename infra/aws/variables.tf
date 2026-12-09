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
