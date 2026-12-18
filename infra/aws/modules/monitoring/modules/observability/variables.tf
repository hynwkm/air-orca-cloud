# ==============================================================================
# [관측성 모듈 - 입력 변수] CloudWatch 알람 및 Grafana IAM 정책 설정 변수
# - 실제 AWS 리전은 루트에서 전달한 기본 provider(서울)를 따른다.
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
  description = "IAM 정책 및 CloudWatch 알람 이름 앞에 붙일 환경 접두사 (예: air-orca-dev)"
  type        = string
}

variable "grafana_role_name" {
  description = "CloudWatch 지표 조회 정책을 연결할 기존 Grafana IAM 역할 이름"
  type        = string
  default     = null
}

variable "booking_function_name" {
  description = "예약 워커 Lambda의 실제 함수 이름 (CloudWatch FunctionName 차원)"
  type        = string
}

variable "booking_dlq_name" {
  description = "예약 DLQ의 실제 SQS 큐 이름 (CloudWatch QueueName 차원)"
  type        = string
}

variable "alarm_topic_arns" {
  description = "알람 발생(ALARM) 시 알림을 전송할 SNS 토픽 ARN 목록 (빈 목록이면 상태만 전환)"
  type        = list(string)
  default     = []
}

variable "manage_grafana_policy" {
  description = "Grafana IAM 역할의 인라인 정책을 이 모듈에서 관리할지 여부 (외부 관리 시 false)"
  type        = bool
  default     = true
}

# 키는 업무 구분(lookup, intake, search, seats 등)이고 값은 실제 Lambda 함수 이름이다. 생략 시 워커와 DLQ만 감시한다.
variable "additional_function_names" {
  description = "워커 외 추가로 오류를 감시할 Lambda 함수 이름 맵 (예: lookup, intake, search, seats 등)"
  type        = map(string)
  default     = {}
  validation {
    condition = alltrue([for k, v in var.additional_function_names :
      k != "worker" && can(regex("^[a-z][a-z0-9_-]{0,31}$", k)) && can(regex("^[A-Za-z0-9_-]{1,64}$", v))
    ])
    error_message = "additional_function_names의 키는 worker를 제외한 영문 소문자 식별자, 값은 유효한 Lambda 함수 이름이어야 합니다."
  }
}

variable "grafana_log_group_arns" {
  description = "Grafana가 CloudWatch Logs를 직접 조회할 로그 그룹 ARN 목록 (빈 목록이면 지표·알람만 허용)"
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for arn in var.grafana_log_group_arns : can(regex("^arn:aws:logs:[a-z0-9-]+:[0-9]{12}:log-group:[A-Za-z0-9_./#-]+$", arn))])
    error_message = "grafana_log_group_arns에는 :* 와일드카드가 없는 CloudWatch 로그 그룹 ARN을 입력하세요."
  }
}

variable "enable_lambda_throttle_alarms" {
  description = "감시 대상 Lambda 함수별 Throttles(동시 실행 제한) 주의·심각 알람 생성 여부"
  type        = bool
  default     = false
}

variable "booking_queue_name" {
  description = "원본 예약 FIFO SQS 큐 이름 (지정 시 ApproximateAgeOfOldestMessage 주의 10초·심각 30초 알람 생성)"
  type        = string
  default     = null
  validation {
    condition     = var.booking_queue_name == null || can(regex("^[A-Za-z0-9_-]{1,75}\\.fifo$", var.booking_queue_name))
    error_message = "booking_queue_name은 .fifo로 끝나는 유효한 SQS FIFO 큐 이름이어야 합니다."
  }
}

variable "aurora_instance_ids" {
  description = "CPU·메모리 알람을 생성할 Aurora MySQL 인스턴스 식별자 맵 (예: { writer = \"...\", reader = \"...\" })"
  type        = map(string)
  default     = {}
  validation {
    condition     = alltrue([for k, id in var.aurora_instance_ids : can(regex("^[a-z][a-z0-9_-]{0,31}$", k)) && can(regex("^[a-z][a-z0-9-]{0,62}$", id))])
    error_message = "aurora_instance_ids에는 유효한 역할 키와 RDS DB 인스턴스 식별자를 입력하세요."
  }
}

variable "aurora_instance_memory_gib" {
  description = "Aurora 인스턴스 1대당 총 메모리(GiB). FreeableMemory 15%/8% 임계값 계산에 사용 (db.r7g.large = 16)"
  type        = number
  default     = 16
  validation {
    condition     = var.aurora_instance_memory_gib > 0
    error_message = "aurora_instance_memory_gib는 0보다 큰 수여야 합니다."
  }
}

variable "rds_proxy_name" {
  description = "연결 사용률(70%/85%) 알람을 생성할 RDS Proxy 이름"
  type        = string
  default     = null
  validation {
    condition     = var.rds_proxy_name == null || can(regex("^[a-zA-Z][a-zA-Z0-9-]{0,62}$", var.rds_proxy_name))
    error_message = "rds_proxy_name에는 유효한 RDS Proxy 이름을 입력하세요."
  }
}

variable "api_gateway" {
  description = "5XXError 오류율(1%/3%, 100표본 이상) 및 Latency p95(1초/2초) 알람을 생성할 REST API 정보"
  type        = object({ api_name = string, stage = string })
  default     = null
}
