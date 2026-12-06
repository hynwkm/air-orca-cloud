# 루트와 세 모듈이 같은 Terraform 및 AWS provider 버전 범위를 사용한다.
terraform {
  required_version = ">= 1.5.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0, < 7.0"
    }
  }
}

# 예약 서비스 모니터링은 팀 공통 AWS 리전(서울)을 사용한다.
provider "aws" {
  region = var.env.region
}

# CloudFront용 WAF는 us-east-1에 생성하므로 별도 provider 별칭을 사용한다.
provider "aws" {
  alias  = "use1"
  region = var.env.waf_region
}

# WAF 규칙은 기본적으로 Count로 관찰하고, enforce_waf_rules가 true이면 관리형 규칙의 원래 동작을 적용한다.
module "waf" {
  source        = "./modules/waf"
  providers     = { aws = aws.use1 }
  name          = "${var.env.name_prefix}-booking-waf"
  enforce_rules = var.env.enforce_waf_rules
  logging       = var.env.waf_logging
}

# 실행 역할과 알람이 같은 함수명을 사용한다. 외부에서 IAM을 관리해도 알람은 추가할 수 있다.
locals {
  additional_function_names = var.env.service_iam == null ? var.env.additional_function_names : tomap({
    lookup = var.env.service_iam.lookup_function_name
    intake = var.env.service_iam.intake_function_name
  })
}

# 함수별 실행 오류와 DLQ 적체를 감시한다. Grafana 정책 관리자는 환경에서 선택한다.
module "observability" {
  source                    = "./modules/observability"
  name_prefix               = var.env.name_prefix
  grafana_role_name         = var.env.grafana_role_name
  manage_grafana_policy     = var.env.manage_grafana_policy
  additional_function_names = local.additional_function_names
  booking_function_name     = var.env.booking_function_name
  booking_dlq_name          = var.env.booking_dlq_name
  alarm_topic_arns          = var.env.alarm_topic_arns
}

# CloudFront 담당자가 배포의 web_acl_id에 연결할 WAF ARN을 출력한다.
output "web_acl_arn" {
  value = module.waf.web_acl_arn
}

# 기존 환경은 service_iam 입력을 추가한 시점부터 네 역할을 생성한다.
module "service_iam" {
  source = "./modules/service_iam"
  count  = var.env.service_iam == null ? 0 : 1

  name_prefix = var.env.name_prefix
  function_names = {
    lookup = local.additional_function_names["lookup"]
    intake = local.additional_function_names["intake"]
    worker = var.env.booking_function_name
  }
  booking_queue_arn   = var.env.service_iam.booking_queue_arn
  proxy_resource_id   = var.env.service_iam.proxy_resource_id
  db_users            = var.env.service_iam.db_users
  secret_arns         = var.env.service_iam.secret_arns
  secret_kms_key_arns = var.env.service_iam.secret_kms_key_arns
  queue_kms_key_arn   = var.env.service_iam.queue_kms_key_arn
}

# 배포 결과를 다른 상태에서 읽을 때 사용한다. 비활성 환경에서는 빈 객체를 반환한다.
output "service_role_arns" {
  description = "Lambda 3종 및 RDS Proxy 역할 ARN. service_iam 생략 시 빈 맵."
  value       = length(module.service_iam) == 0 ? tomap({}) : tomap(module.service_iam[0])
}
