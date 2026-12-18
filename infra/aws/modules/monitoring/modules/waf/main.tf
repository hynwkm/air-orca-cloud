# ==============================================================================
# [WAF 모듈] CloudFront용 AWS WAFv2 Web ACL 및 상세 로깅 구성
# - 배포 리전: 반드시 us-east-1 (루트의 aws.use1 provider를 통해 전달)
# - 연동 대상: CloudFront 배포의 web_acl_id에 본 모듈의 web_acl_arn 출력값 연결
# ==============================================================================

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.0"
    }
  }
}

# 루트에서 전달한 WAF 이름을 사용한다. (-known-bad-inputs 접미사 포함 CloudWatch 지표명 128자 제한 준수)
variable "project_name" {
  description = "생성할 WAFv2 Web ACL 및 기본 CloudWatch 지표 이름"
  type        = string
  default     = "air-orca-booking-waf"
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,111}$", var.project_name)) && !contains(["All", "Default_Action"], var.project_name)
    error_message = "WAF 이름은 영문, 숫자, 하이픈, 밑줄로 1~111자이며 예약 지표명 All, Default_Action은 피하세요."
  }
}

# common-rule-set의 동작 모드 제어 (false: Count로 오탐 모니터링, true: 관리형 규칙 원래 동작 적용)
variable "enforce_rules" {
  description = "AWSManagedRulesCommonRuleSet 및 속도 제한 규칙 차단 적용 여부 (false면 Count 모드)"
  type        = bool
  default     = false
}

# 선택 사항: IP당 5분 요청 상한 (제주항공 평시 혼잡 기준 초과 이상 트래픽/봇 완화용)
variable "rate_limit" {
  description = "IP당 5분 최대 요청 수 제한 (10 이상, null이면 속도 제한 규칙 비활성)"
  type        = number
  default     = null
  validation {
    condition     = var.rate_limit == null || (var.rate_limit >= 10 && var.rate_limit <= 2000000000 && floor(var.rate_limit) == var.rate_limit)
    error_message = "rate_limit은 10 이상 2,000,000,000 이하의 정수로 입력하세요."
  }
}

resource "aws_wafv2_web_acl" "booking" {
  name  = var.project_name
  scope = "CLOUDFRONT"

  # 규칙 평가 후 차단 등의 최종 결정이 없으면 정상 요청으로 통과시킨다.
  default_action {
    allow {}
  }

  # 규칙 1: AWS 관리형 공통 웹 공격 탐지 규칙 (XSS, 일반 인젝션 등)
  rule {
    name     = "common-rule-set"
    priority = 1

    # enforce_rules 값에 따라 Count(관찰) 또는 None(규칙 그룹 기본 차단 동작 유지)을 선택한다.
    override_action {
      dynamic "count" {
        for_each = var.enforce_rules ? [] : [1]
        content {}
      }
      dynamic "none" {
        for_each = var.enforce_rules ? [1] : []
        content {}
      }
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.project_name}-common"
      sampled_requests_enabled   = false
    }
  }

  # 규칙 2: AWS 관리형 알려진 악성 입력 탐지 규칙 (Log4j2 CVE-2021-44228 등)
  rule {
    name     = "known-bad-inputs-rule-set"
    priority = 2

    # Log4j2(CVE-2021-44228) 등 치명적 취약점 차단 및 Checkov CKV_AWS_192 정책 준수를 위해 차단 동작(none)을 고정한다.
    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.project_name}-known-bad-inputs"
      sampled_requests_enabled   = false
    }
  }

  # 규칙 3 (선택): IP 기반 5분 요청 속도 제한 (enforce_rules에 따라 Count 또는 Block 적용)
  dynamic "rule" {
    for_each = var.rate_limit == null ? [] : [var.rate_limit]
    content {
      name     = "rate-limit"
      priority = 3

      action {
        dynamic "count" {
          for_each = var.enforce_rules ? [] : [1]
          content {}
        }
        dynamic "block" {
          for_each = var.enforce_rules ? [1] : []
          content {}
        }
      }

      statement {
        rate_based_statement {
          limit              = rule.value
          aggregate_key_type = "IP"
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "${var.project_name}-rate-limit"
        sampled_requests_enabled   = false
      }
    }
  }

  # Web ACL 전체 지표를 CloudWatch에 기록한다. (요청 본문/헤더 샘플링은 개인정보 및 비용 관리를 위해 비활성화)
  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = var.project_name
    sampled_requests_enabled   = false
  }
}

# CloudFront 담당자가 배포의 web_acl_id에 연결할 Web ACL ARN
output "web_acl_arn" {
  description = "생성된 CloudFront용 WAFv2 Web ACL ARN"
  value       = aws_wafv2_web_acl.booking.arn
}

# ------------------------------------------------------------------------------
# WAF 상세 로깅 (선택 사항)
# - AWS WAF 로그 그룹은 반드시 us-east-1에 위치하며 이름이 aws-waf-logs- 로 시작해야 한다.
# - 전달하는 ARN 끝에 :* 와일드카드를 붙이지 않는다.
# ------------------------------------------------------------------------------
variable "logging" {
  description = "WAF 요청 상세 로그를 저장할 us-east-1 CloudWatch 로그 그룹 설정 (생략 시 로깅 비활성)"
  type        = object({ log_group_arn = string })
  default     = null
  validation {
    condition     = var.logging == null ? true : can(regex("^arn:aws:logs:us-east-1:[0-9]{12}:log-group:aws-waf-logs-[A-Za-z0-9_./#-]+$", var.logging.log_group_arn))
    error_message = "us-east-1의 aws-waf-logs- 접두사로 시작하는 CloudWatch 로그 그룹 ARN을 입력하세요."
  }
}

# 상세 로그 기록 시 인증 토큰(Authorization), 쿠키(Cookie), 쿼리 파라미터의 민감정보를 마스킹한다.
resource "aws_wafv2_web_acl_logging_configuration" "booking" {
  count                   = var.logging == null ? 0 : 1
  resource_arn            = aws_wafv2_web_acl.booking.arn
  log_destination_configs = [var.logging.log_group_arn]

  redacted_fields {
    single_header { name = "authorization" }
  }
  redacted_fields {
    single_header { name = "cookie" }
  }
  redacted_fields {
    query_string {}
  }
}
