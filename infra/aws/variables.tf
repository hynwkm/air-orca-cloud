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

variable "lambda_runtime" {
  description = "value"
  default     = "value"
  type        = string
}
