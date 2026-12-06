# AWS provider 설정은 루트에서 상속하고, 이 모듈에서 사용할 버전 범위를 선언한다.
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0, < 7.0"
    }
  }
}

# 루트의 프로젝트·환경 접두사를 네 역할 이름에 공통으로 붙인다.
variable "name_prefix" {
  type = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,52}$", var.name_prefix))
    error_message = "역할 이름 접두사는 영문, 숫자, 하이픈, 밑줄만 사용하여 1~52자를 사용하세요."
  }
}

# 함수별 기본 로그 그룹(/aws/lambda/<함수명>)을 지정할 때 쓰는 실제 함수 이름이다.
variable "function_names" {
  type = object({ lookup = string, intake = string, worker = string })
  validation {
    condition     = length(distinct(values(var.function_names))) == 3 && alltrue([for n in values(var.function_names) : can(regex("^[a-zA-Z0-9_-]{1,64}$", n))])
    error_message = "조회·접수·워커의 서로 다른 Lambda 함수 이름 세 개를 입력하세요."
  }
}

# 접수·워커가 사용하는 원본 예약 FIFO 큐의 전체 ARN을 전달한다.
variable "booking_queue_arn" {
  type = string
  validation {
    condition     = can(regex("^arn:aws:sqs:[a-z0-9-]+:[0-9]{12}:[a-zA-Z0-9_-]+\\.fifo$", var.booking_queue_arn))
    error_message = "예약 처리 FIFO 큐의 ARN을 입력하세요."
  }
}

# DB 담당자가 제공한 prx- 형식의 ID로 IAM 접속 대상 ARN을 만든다.
variable "proxy_resource_id" {
  type = string
  validation {
    condition     = can(regex("^prx-[a-zA-Z0-9]+$", var.proxy_resource_id))
    error_message = "RDS Proxy 리소스 ID(prx-...)를 입력하세요."
  }
}

# 조회·워커의 MySQL 계정명은 각 Secret에 저장한 username과 일치해야 한다.
variable "db_users" {
  type = object({ lookup = string, worker = string })
  validation {
    condition     = var.db_users.lookup != var.db_users.worker && alltrue([for u in values(var.db_users) : can(regex("^[a-zA-Z0-9_]+$", u))])
    error_message = "서로 다른 조회·워커 DB 계정명을 영문·숫자·밑줄로 입력하세요."
  }
}

# Proxy가 두 계정의 자격 증명을 읽을 수 있도록 Secrets Manager의 전체 ARN을 받는다.
variable "secret_arns" {
  type = object({ lookup = string, worker = string })
  validation {
    condition     = var.secret_arns.lookup != var.secret_arns.worker && alltrue([for arn in values(var.secret_arns) : can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[a-zA-Z0-9/_+=.@-]+$", arn))])
    error_message = "두 DB 계정에 해당하는 서로 다른 Secret 전체 ARN을 입력하세요."
  }
}

# DB Secret을 고객 관리형 키로 암호화했다면 해당 키 ARN을 목록으로 전달한다.
variable "secret_kms_key_arns" {
  type    = list(string)
  default = []
  validation {
    condition     = alltrue([for k in var.secret_kms_key_arns : can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/[a-zA-Z0-9-]+$", k))])
    error_message = "Secret에 사용한 고객 관리형 KMS 키의 전체 ARN을 입력하세요."
  }
}

# 예약 큐가 고객 관리형 키를 사용하는 경우에만 해당 키 ARN을 전달한다.
variable "queue_kms_key_arn" {
  type    = string
  default = null
  validation {
    condition     = var.queue_kms_key_arn == null || can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/[a-zA-Z0-9-]+$", var.queue_kms_key_arn))
    error_message = "큐에 사용한 고객 관리형 KMS 키의 전체 ARN을 입력하세요."
  }
}
