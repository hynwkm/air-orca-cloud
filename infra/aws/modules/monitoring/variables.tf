# ==============================================================================
# [루트 입력 변수] 환경별 배포 설정(env) 및 plan 단계 입력 검증 규칙
# - 실제 값은 terraform.tfvars.example을 참고해 terraform.tfvars에 작성한다.
# ==============================================================================

variable "env" {
  description = "환경별 AWS 리전, 이름 접두사, WAF/모니터링/서비스 IAM 통합 설정"
  nullable    = false
  type = object({
    region      = string # 기본 리전 (예: ap-northeast-2)
    waf_region  = string # CloudFront WAF 리전 (반드시 us-east-1)
    name_prefix = string # 모든 리소스 이름 앞에 붙는 환경 접두사 (예: air-orca-dev)

    # Grafana 연동 설정 (외부에서 역할 정책을 관리하면 manage_grafana_policy = false)
    manage_grafana_policy = optional(bool, true)
    grafana_role_name     = optional(string)

    # 모니터링 기본 대상 (워커 Lambda 및 예약 DLQ)
    booking_function_name = string
    booking_dlq_name      = string

    # service_iam 미사용 환경에서 조회(lookup)·접수(intake) Lambda 알람만 추가할 때 사용
    additional_function_names = optional(map(string), {})

    # 서비스 IAM 역할 4종(Lambda 3종 + RDS Proxy)을 이 루트에서 함께 생성할 때만 지정
    service_iam = optional(object({
      lookup_function_name   = string
      intake_function_name   = string
      extra_lookup_functions = optional(map(string), {})
      booking_queue_arn      = string
      proxy_resource_id      = string
      db_users               = object({ lookup = string, worker = string })
      secret_arns            = object({ lookup = string, worker = string })
      secret_kms_key_arns    = optional(list(string), [])
      queue_kms_key_arn      = optional(string)
    }))

    # WAF 상세 로그·차단·속도 제한 설정
    waf_logging       = optional(object({ log_group_arn = string })) # us-east-1의 aws-waf-logs-* 로그 그룹 ARN
    enforce_waf_rules = optional(bool, false)                        # false: Count(관찰), true: 관리형 규칙·속도 제한 차단 적용
    waf_rate_limit    = optional(number)                             # IP당 5분 최대 요청 수 제한 (선택)

    # CloudWatch 알람 및 확장 관측성 설정 (Air Orca 설계 가이드 11~12쪽)
    alarm_topic_arns              = optional(list(string), [])
    grafana_log_group_arns        = optional(list(string), [])
    enable_lambda_throttle_alarms = optional(bool, false)
    booking_queue_name            = optional(string)
    aurora_instance_ids           = optional(map(string), {})
    aurora_instance_memory_gib    = optional(number, 16)
    rds_proxy_name                = optional(string)
    api_gateway                   = optional(object({ api_name = string, stage = string }))
  })

  validation {
    condition     = can(regex("^[a-z]{2}(-[a-z]+)+-[0-9]+$", var.env.region))
    error_message = "region은 올바른 AWS 리전 코드(예: ap-northeast-2)로 입력하세요."
  }

  validation {
    condition     = var.env.waf_region == "us-east-1"
    error_message = "CloudFront용 WAF는 us-east-1 리전을 사용합니다."
  }

  # 리소스 이름을 자동 치환하지 않고 잘못된 공통 접두사를 plan 단계에서 알려 준다.
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,52}$", var.env.name_prefix))
    error_message = "name_prefix는 영문, 숫자, 하이픈, 밑줄만 사용하여 1~52자로 입력하세요."
  }

  # Grafana 정책을 이 루트에서 관리하는 경우 대상 IAM 역할명이 반드시 필요하다.
  validation {
    condition     = !var.env.manage_grafana_policy || can(regex("^[a-zA-Z0-9+=,.@_-]{1,64}$", var.env.grafana_role_name))
    error_message = "Grafana 정책을 이 루트가 관리하면 기존 IAM 역할 이름을 입력하세요."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,64}$", var.env.booking_function_name))
    error_message = "booking_function_name에는 워커 함수의 실제 이름을 입력하세요."
  }

  # 기존 표준 큐 환경도 지원하되, FIFO 예약 역할을 구성하는 환경은 DLQ 역시 .fifo 큐여야 한다.
  validation {
    condition = can(regex("^[A-Za-z0-9_-]{1,80}$|^[A-Za-z0-9_-]{1,75}\\.fifo$", var.env.booking_dlq_name)) && (
      var.env.service_iam == null || can(regex("\\.fifo$", var.env.booking_dlq_name))
    )
    error_message = "booking_dlq_name은 실제 큐 이름(최대 80자)이며, 예약 FIFO 큐의 DLQ 이름은 .fifo로 끝나야 합니다."
  }

  # 함수명 출처 이원화 방지: service_iam을 켜면 해당 객체의 함수명을 그대로 사용한다.
  validation {
    condition     = var.env.service_iam == null || length(var.env.additional_function_names) == 0
    error_message = "service_iam을 사용하면 조회·접수 이름은 해당 객체에서 가져옵니다. additional_function_names는 생략하세요."
  }

  # 알람 대상 함수 키는 lookup/intake 등 예약어(worker 제외)만 허용하며, 함수명은 서로 중복될 수 없다.
  validation {
    condition = alltrue([for task, name in var.env.additional_function_names :
      task != "worker" && can(regex("^[a-z][a-z0-9_-]{0,31}$", task)) && can(regex("^[A-Za-z0-9_-]{1,64}$", name))
    ]) && length(distinct(concat([var.env.booking_function_name], values(var.env.additional_function_names)))) == length(var.env.additional_function_names) + 1
    error_message = "추가 알람 키는 worker를 제외한 영문 소문자 식별자로 지정하고 워커와 겹치지 않는 서로 다른 실제 함수명을 입력하세요."
  }

  # service_iam.extra_lookup_functions 키는 lookup·intake·worker와 겹칠 수 없고 함수명도 서로 달라야 한다.
  validation {
    condition = var.env.service_iam == null || (
      alltrue([for k, n in var.env.service_iam.extra_lookup_functions :
        !contains(["lookup", "intake", "worker"], k) && can(regex("^[a-z][a-z0-9_-]{0,31}$", k)) && can(regex("^[A-Za-z0-9_-]{1,64}$", n))
      ]) &&
      length(distinct(concat(
        [var.env.booking_function_name, var.env.service_iam.lookup_function_name, var.env.service_iam.intake_function_name],
        values(var.env.service_iam.extra_lookup_functions)
      ))) == length(var.env.service_iam.extra_lookup_functions) + 3
    )
    error_message = "service_iam.extra_lookup_functions는 lookup·intake·worker와 겹치지 않는 키와 서로 다른 함수명을 입력하세요."
  }

  # CloudWatch 알람 액션은 동일 리전의 표준 SNS 토픽만 지원한다(.fifo 미지원).
  validation {
    condition = alltrue([
      for arn in var.env.alarm_topic_arns :
      can(regex("^arn:aws:sns:[a-z0-9-]+:[0-9]{12}:[A-Za-z0-9_-]+$", arn)) && try(split(":", arn)[3] == var.env.region, false)
    ])
    error_message = "alarm_topic_arns에는 기본 리전(region)과 같은 리전의 표준 SNS 토픽 ARN을 입력하세요."
  }

  # service_iam의 예약 FIFO 큐는 기본 리전(region)과 같은 리전이어야 한다.
  validation {
    condition     = var.env.service_iam == null || try(split(":", var.env.service_iam.booking_queue_arn)[3] == var.env.region, false)
    error_message = "service_iam.booking_queue_arn은 기본 리전(region)과 같은 리전의 ARN을 입력하세요."
  }
}
