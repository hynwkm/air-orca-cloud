# ==============================================================================
# [서비스 IAM 모듈 - 입력 변수] Lambda 3종 및 RDS Proxy IAM 역할 생성용 입력 정의
# - 각 담당자(Lambda/SQS/DB)가 제공한 실제 리소스 식별자 및 ARN 형식을 plan 단계에서 검증한다.
# ==============================================================================

terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0, < 7.0"
    }
  }
}

variable "name_prefix" {
  description = "네 개 IAM 역할 이름 앞에 공통으로 붙일 프로젝트·환경 접두사"
  type        = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{1,52}$", var.name_prefix))
    error_message = "역할 이름 접두사는 영문, 숫자, 하이픈, 밑줄만 사용하여 1~52자를 사용하세요."
  }
}

# 각 함수의 기본 CloudWatch 로그 그룹(/aws/lambda/<함수명>) 쓰기 권한 범위를 제한하기 위해 사용한다.
variable "function_names" {
  description = "조회(lookup)·접수(intake)·워커(worker) Lambda의 실제 함수 이름"
  type        = object({ lookup = string, intake = string, worker = string })
  validation {
    condition     = length(distinct(values(var.function_names))) == 3 && alltrue([for n in values(var.function_names) : can(regex("^[a-zA-Z0-9_-]{1,64}$", n))])
    error_message = "조회·접수·워커의 서로 다른 Lambda 함수 이름 세 개를 입력하세요."
  }
}

# 항공편 검색·좌석 조회·내 예약 조회·결제 결과 조회처럼 lookup 역할을 공유하는 추가 조회 함수 로그 그룹용
variable "extra_lookup_function_names" {
  description = "lookup 실행 역할을 공유하는 추가 조회 Lambda 함수 이름 목록 (항공편 검색, 좌석 조회, 결과 조회 등)"
  type        = list(string)
  default     = []
  validation {
    condition     = length(distinct(var.extra_lookup_function_names)) == length(var.extra_lookup_function_names) && alltrue([for n in var.extra_lookup_function_names : can(regex("^[a-zA-Z0-9_-]{1,64}$", n))])
    error_message = "extra_lookup_function_names에는 중복되지 않는 유효한 Lambda 함수 이름을 입력하세요."
  }
}

# 접수(SendMessage)와 워커(Receive/DeleteMessage)가 접근할 원본 예약 FIFO 큐의 ARN (DLQ가 아님에 주의)
variable "booking_queue_arn" {
  description = "접수·워커 Lambda가 사용하는 원본 예약 FIFO SQS 큐 ARN"
  type        = string
  validation {
    condition     = can(regex("^arn:aws:sqs:[a-z0-9-]+:[0-9]{12}:[a-zA-Z0-9_-]+\\.fifo$", var.booking_queue_arn))
    error_message = "예약 처리 FIFO 큐의 ARN을 입력하세요."
  }
}

# RDS Proxy ARN의 마지막 세그먼트(prx-...)로, rds-db:connect 권한의 대상 리소스 구성에 사용한다.
variable "proxy_resource_id" {
  description = "RDS Proxy 리소스 ID (예: prx-0123456789abcdef0)"
  type        = string
  validation {
    condition     = can(regex("^prx-[a-zA-Z0-9]+$", var.proxy_resource_id))
    error_message = "RDS Proxy 리소스 ID(prx-...)를 입력하세요."
  }
}

# 조회·워커의 MySQL 계정명은 RDS Proxy에 연결된 각 Secret의 username 값과 반드시 일치해야 한다.
variable "db_users" {
  description = "조회(lookup) 및 워커(worker) Lambda가 IAM 인증으로 접속할 MySQL DB 계정명"
  type        = object({ lookup = string, worker = string })
  validation {
    condition     = var.db_users.lookup != var.db_users.worker && alltrue([for u in values(var.db_users) : can(regex("^[a-zA-Z0-9_]+$", u))])
    error_message = "서로 다른 조회·워커 DB 계정명을 영문·숫자·밑줄로 입력하세요."
  }
}

# RDS Proxy가 백엔드 Aurora DB 인증에 사용할 Secrets Manager Secret 전체 ARN
variable "secret_arns" {
  description = "조회·워커 DB 계정의 자격 증명이 담긴 Secrets Manager Secret ARN"
  type        = object({ lookup = string, worker = string })
  validation {
    condition     = var.secret_arns.lookup != var.secret_arns.worker && alltrue([for arn in values(var.secret_arns) : can(regex("^arn:aws:secretsmanager:[a-z0-9-]+:[0-9]{12}:secret:[a-zA-Z0-9/_+=.@-]+$", arn))])
    error_message = "두 DB 계정에 해당하는 서로 다른 Secret 전체 ARN을 입력하세요."
  }
}

# Secret을 AWS 기본 키가 아닌 고객 관리형 KMS 키(CMK)로 암호화한 경우에만 지정한다.
variable "secret_kms_key_arns" {
  description = "DB Secret 암호화에 사용된 고객 관리형 KMS 키 ARN 목록 (기본 키 사용 시 빈 목록)"
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for k in var.secret_kms_key_arns : can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/[a-zA-Z0-9-]+$", k))])
    error_message = "Secret에 사용한 고객 관리형 KMS 키의 전체 ARN을 입력하세요."
  }
}

# 예약 SQS 큐를 고객 관리형 KMS 키(CMK)로 암호화한 경우에만 지정한다.
variable "queue_kms_key_arn" {
  description = "예약 FIFO 큐 암호화에 사용된 고객 관리형 KMS 키 ARN (SQS 관리형 암호화 시 null)"
  type        = string
  default     = null
  validation {
    condition     = var.queue_kms_key_arn == null || can(regex("^arn:aws:kms:[a-z0-9-]+:[0-9]{12}:key/[a-zA-Z0-9-]+$", var.queue_kms_key_arn))
    error_message = "큐에 사용한 고객 관리형 KMS 키의 전체 ARN을 입력하세요."
  }
}
