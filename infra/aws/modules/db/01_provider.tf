terraform {
  required_version = ">= 1.11, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "ap-northeast-2"
}

# DB 접속용 암호 설정 / 실행 시 입력
variable "db_password" {
  description = "Aurora 관리자 암호"
  type        = string
  sensitive   = true
  ephemeral   = true
}
