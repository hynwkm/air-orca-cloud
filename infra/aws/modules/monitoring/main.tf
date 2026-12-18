# ==============================================================================
# [루트 모듈] Air Orca 예약 서비스 보안(WAF)·모니터링·서비스 IAM 통합 구성
# - 기본 리전(ap-northeast-2): CloudWatch 알람, Grafana IAM 정책, 서비스 IAM 역할
# - 버지니아 북부(us-east-1): CloudFront 연결용 WAFv2 Web ACL
# ==============================================================================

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

# 예약 서비스 모니터링 및 IAM 리소스를 배포할 기본 AWS 리전(서울)
provider "aws" {
  region = var.env.region
}

# CloudFront용 WAFv2(scope = CLOUDFRONT)는 AWS 제약상 반드시 us-east-1에 생성해야 한다.
provider "aws" {
  alias  = "use1"
  region = var.env.waf_region
}

# ------------------------------------------------------------------------------
# 1. Edge 보안 (WAFv2 Web ACL)
# - 초기 배포 시 enforce_waf_rules = false(Count 모드)로 오탐 여부를 관찰한 뒤 true로 전환한다.
# - 출력값 web_acl_arn은 CloudFront 배포의 web_acl_id에 연결한다.
# ------------------------------------------------------------------------------
module "waf" {
  source        = "./modules/waf"
  providers     = { aws = aws.use1 }
  project_name  = "${var.env.name_prefix}-booking-waf"
  enforce_rules = var.env.enforce_waf_rules
  rate_limit    = var.env.waf_rate_limit
  logging       = var.env.waf_logging
}

# CloudFront 담당자가 배포의 web_acl_id에 연결할 WAF ARN을 출력한다.
output "web_acl_arn" {
  description = "CloudFront 배포의 web_acl_id에 연결할 WAFv2 Web ACL ARN"
  value       = module.waf.web_acl_arn
}

# ------------------------------------------------------------------------------
# 2. 관측성 (CloudWatch 알람 및 Grafana 조회 권한)
# - service_iam을 켜면 조회·접수·추가 조회 함수명을 service_iam에서 자동 연동하고,
#   외부에서 IAM을 관리할 때는 additional_function_names 입력값을 사용한다.
# ------------------------------------------------------------------------------
locals {
  additional_function_names = var.env.service_iam == null ? var.env.additional_function_names : merge(
    var.env.service_iam.extra_lookup_functions,
    {
      lookup = var.env.service_iam.lookup_function_name
      intake = var.env.service_iam.intake_function_name
    }
  )
}

# 함수별 실행 오류(Errors)·Throttles, 예약 큐·DLQ 적체, Aurora/Proxy/API Gateway 지표를 감시한다.
module "observability" {
  source                        = "./modules/observability"
  name_prefix                   = var.env.name_prefix
  grafana_role_name             = var.env.grafana_role_name
  manage_grafana_policy         = var.env.manage_grafana_policy
  grafana_log_group_arns        = var.env.grafana_log_group_arns
  additional_function_names     = local.additional_function_names
  booking_function_name         = var.env.booking_function_name
  booking_dlq_name              = var.env.booking_dlq_name
  alarm_topic_arns              = var.env.alarm_topic_arns
  enable_lambda_throttle_alarms = var.env.enable_lambda_throttle_alarms
  booking_queue_name            = var.env.booking_queue_name
  aurora_instance_ids           = var.env.aurora_instance_ids
  aurora_instance_memory_gib    = var.env.aurora_instance_memory_gib
  rds_proxy_name                = var.env.rds_proxy_name
  api_gateway                   = var.env.api_gateway
}

# ------------------------------------------------------------------------------
# 3. 서비스 IAM (선택 사항: var.env.service_iam 지정 시에만 생성)
# - Lambda 3종(조회·접수·워커) 및 RDS Proxy 실행 역할을 생성한다.
# - 주의: 타 Terraform 상태(State)에서 동일 역할을 관리 중이면 중복 생성으로 충돌하므로 생략한다.
# ------------------------------------------------------------------------------
module "service_iam" {
  source = "./modules/service_iam"
  count  = var.env.service_iam == null ? 0 : 1

  name_prefix = var.env.name_prefix
  function_names = {
    lookup = local.additional_function_names["lookup"]
    intake = local.additional_function_names["intake"]
    worker = var.env.booking_function_name
  }
  extra_lookup_function_names = values(var.env.service_iam.extra_lookup_functions)
  booking_queue_arn           = var.env.service_iam.booking_queue_arn
  proxy_resource_id           = var.env.service_iam.proxy_resource_id
  db_users                    = var.env.service_iam.db_users
  secret_arns                 = var.env.service_iam.secret_arns
  secret_kms_key_arns         = var.env.service_iam.secret_kms_key_arns
  queue_kms_key_arn           = var.env.service_iam.queue_kms_key_arn
}

# 서비스 담당자(Lambda/DB)가 참조할 역할 ARN 묶음. service_iam 비활성 환경에서는 빈 맵({})을 반환한다.
output "service_role_arns" {
  description = "Lambda 3종 및 RDS Proxy 역할 ARN. service_iam 생략 시 빈 맵."
  value       = length(module.service_iam) == 0 ? tomap({}) : tomap(module.service_iam[0])
}
