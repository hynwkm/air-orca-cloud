# 이 모듈에 필요한 AWS provider와 버전 범위를 선언한다.
# 실제 리전 설정은 루트 main.tf에서 전달하는 aws.use1을 사용한다.
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0, < 7.0"
    }
  }
}

# 루트에서 전달한 WAF 이름을 사용한다. 이름을 생략하면 기본값을 사용한다.
variable "name" {
  type    = string
  default = "air-orca-booking-waf"
  # ACL 이름을 두 지표에도 쓴다. -common 접미사를 포함해 지표 이름을 128자 이내로 둔다.
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]{1,121}$", var.name)) && !contains(["All", "Default_Action"], var.name)
    error_message = "WAF 이름은 영문, 숫자, 하이픈, 밑줄로 1~121자이며 예약 지표명 All, Default_Action은 피하세요."
  }
}

# false는 규칙 그룹의 최종 결과를 Count로, true는 관리형 규칙의 원래 동작으로 적용한다.
variable "enforce_rules" {
  type    = bool
  default = false
}

resource "aws_wafv2_web_acl" "booking" {
  name  = var.name
  scope = "CLOUDFRONT"

  # 규칙 평가 후 차단 등의 최종 결정이 없으면 요청을 통과시킨다.
  default_action {
    allow {}
  }

  rule {
    name     = "common-rule-set"
    priority = 1
    # 그룹 안에서는 첫 종료 규칙에서 평가가 끝나며, Count는 그 결과에 적용된다.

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
    # AWS가 관리하는 공통 웹 공격 탐지 규칙 그룹을 적용한다.
    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }

    # 공통 규칙 그룹의 처리 건수를 CloudWatch에 기록한다.
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-common"
      sampled_requests_enabled   = false
    }
  }

  # Log4j 등 알려진 악성 입력 패턴을 탐지하는 AWS 관리형 규칙 그룹
  rule {
    name     = "known-bad-inputs"
    priority = 2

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
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "${var.name}-known-bad-inputs"
      sampled_requests_enabled   = false
    }
  }

  # Web ACL 전체 지표를 기록한다. 개별 요청 샘플 수집은 꺼 둔다.
  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = var.name
    sampled_requests_enabled   = false
  }
}

# 루트에서 module.waf.web_acl_arn으로 참조해 CloudFront의 web_acl_id에 연결한다.
output "web_acl_arn" {
  value = aws_wafv2_web_acl.booking.arn
}

# 요청별 QA 증적이 필요할 때 기존 로그 그룹을 연결한다. ARN에는 스트림 와일드카드를 붙이지 않는다.
variable "logging" {
  type    = object({ log_group_arn = string })
  default = null
  validation {
    condition     = var.logging == null ? true : can(regex("^arn:aws:logs:us-east-1:[0-9]{12}:log-group:aws-waf-logs-[A-Za-z0-9_./#-]+$", var.logging.log_group_arn))
    error_message = "us-east-1의 aws-waf-logs- 접두사로 시작하는 CloudWatch 로그 그룹 ARN을 입력하세요."
  }
}

# WAF 지표 수집은 항상 켜 둔다. 상세 로그를 켠 환경에서는 인증 헤더·쿠키·쿼리 문자열을 가린다.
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
