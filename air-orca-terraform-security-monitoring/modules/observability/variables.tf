# 모듈이 지원하는 Terraform·AWS provider 버전을 선언한다.
# 실제 AWS 리전은 루트에서 설정한 기본 provider를 따른다.
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0, < 7.0"
    }
  }
}

# IAM 정책과 알람 이름 앞에 붙일 프로젝트·환경 이름. 예: air-orca-dev
variable "name_prefix" {
  type = string
}

# Grafana 조회 정책을 연결할 기존 IAM 역할의 이름을 받는다.
variable "grafana_role_name" {
  type    = string
  default = null
}

# CloudWatch의 FunctionName 차원에 사용할 예약 Lambda 함수 이름을 받는다.
variable "booking_function_name" {
  type = string
}

# CloudWatch의 QueueName 차원에는 예약 DLQ의 큐 이름을 넣는다.
variable "booking_dlq_name" {
  type = string
}

# 경보 전환 시 알림을 보낼 SNS 토픽 ARN 목록. 비워 두면 알람 상태만 바뀐다.
variable "alarm_topic_arns" {
  type    = list(string)
  default = []
}

# 기본은 기존 동작과 동일하다. 역할 소유자가 직접 정책을 관리하면 false로 설정한다.
variable "manage_grafana_policy" {
  type    = bool
  default = true
}

# 키는 업무 구분, 값은 실제 함수 이름이다. 생략하면 워커와 DLQ만 감시한다.
variable "additional_function_names" {
  type    = map(string)
  default = {}
  validation {
    condition     = alltrue([for k in keys(var.additional_function_names) : contains(["lookup", "intake"], k)])
    error_message = "추가 알람은 lookup과 intake 키를 지원합니다."
  }
}
