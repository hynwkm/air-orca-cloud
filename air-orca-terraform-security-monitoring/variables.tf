# 서울 서비스, 미국 동부 WAF, 선택적 서비스 IAM을 한 환경 단위로 설정한다.
variable "env" {
  nullable = false
  type = object({
    region      = string
    waf_region  = string
    name_prefix = string
    # 기본값은 기존 Grafana 역할에 지표 조회 정책을 붙인다.
    manage_grafana_policy = optional(bool, true)
    grafana_role_name     = optional(string)
    booking_function_name = string
    booking_dlq_name      = string
    # 외부 역할을 쓰는 환경에서만 조회·접수 알람 대상을 별도로 지정한다.
    additional_function_names = optional(map(string), {})

    # 객체를 지정하면 IAM 역할 4개를 생성한다. 워커 이름은 booking_function_name에서 공유한다.
    service_iam = optional(object({
      lookup_function_name = string
      intake_function_name = string
      booking_queue_arn    = string
      proxy_resource_id    = string
      db_users             = object({ lookup = string, worker = string })
      secret_arns          = object({ lookup = string, worker = string })
      secret_kms_key_arns  = optional(list(string), [])
      queue_kms_key_arn    = optional(string)
    }))
    # WAF 로그를 남길 기존 us-east-1 CloudWatch 로그 그룹을 지정한다.
    waf_logging       = optional(object({ log_group_arn = string }))
    enforce_waf_rules = optional(bool, false)
    alarm_topic_arns  = optional(list(string), [])
  })

  validation {
    condition     = var.env.waf_region == "us-east-1"
    error_message = "CloudFront용 WAF는 us-east-1 리전을 사용합니다."
  }

  # 리소스 이름을 자동 치환하지 않고 잘못된 공통 접두사를 plan 단계에서 알려 준다.
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,52}$", var.env.name_prefix))
    error_message = "name_prefix는 영문, 숫자, 하이픈, 밑줄만 사용하여 1~52자로 입력하세요."
  }

  validation {
    condition     = !var.env.manage_grafana_policy || can(regex("^[a-zA-Z0-9+=,.@_-]{1,64}$", var.env.grafana_role_name))
    error_message = "Grafana 정책을 이 루트가 관리하면 기존 IAM 역할 이름을 입력하세요."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,64}$", var.env.booking_function_name))
    error_message = "booking_function_name에는 워커 함수의 실제 이름을 입력하세요."
  }

  # 기존 표준 큐 환경도 지원한다. FIFO 예약 역할을 구성한 환경은 FIFO DLQ를 사용한다.
  validation {
    condition = can(regex("^[A-Za-z0-9_-]{1,80}$|^[A-Za-z0-9_-]{1,75}\\.fifo$", var.env.booking_dlq_name)) && (
      var.env.service_iam == null || can(regex("\\.fifo$", var.env.booking_dlq_name))
    )
    error_message = "booking_dlq_name은 실제 큐 이름(최대 80자)이며, 예약 FIFO 큐의 DLQ 이름은 .fifo로 끝나야 합니다."
  }

  validation {
    condition     = var.env.service_iam == null || length(var.env.additional_function_names) == 0
    error_message = "service_iam을 사용하면 조회·접수 이름은 해당 객체에서 가져옵니다. additional_function_names는 생략하세요."
  }

  validation {
    condition = alltrue([for task, name in var.env.additional_function_names :
      contains(["lookup", "intake"], task) && can(regex("^[A-Za-z0-9_-]{1,64}$", name))
    ]) && length(distinct(concat([var.env.booking_function_name], values(var.env.additional_function_names)))) == length(var.env.additional_function_names) + 1
    error_message = "추가 알람은 lookup 또는 intake로 지정하고 워커와 겹치지 않는 서로 다른 실제 함수명을 입력하세요."
  }
}
