# VPC 모듈 호출
module "vpc" {
  source = "./modules/vpc"

  providers = {
    aws = aws.network
  }

  aws_region   = var.aws_region
  project_name = var.project_name
  vpc_cidr     = var.vpc_cidr
}
# 팀장님의 기존 WAF 모듈 호출
module "waf" {
  source = "../../air-orca-cloud-MT/air-orca-cloud-aws-monitoring/modules/waf"

  providers = {
    aws = aws.use1
  }

  name          = "air-orca-booking-waf"
  enforce_rules = false
}

# Edge 모듈 호출
module "edge" {
  source         = "./modules/edge"
  domain_name    = var.domain_name
  hosted_zone_id = var.hosted_zone_id
  providers = {
    aws          = aws
    aws.virginia = aws.use1
  }

  aws_region   = var.aws_region
  project_name = var.project_name

  # API Gateway 연동 전까지 비워 둠
  api_origin_domain = ""
  api_origin_path   = ""

  # 기존 WAF 자동 연결
  waf_web_acl_arn = module.waf.web_acl_arn

  # S3 강제 삭제 방지
  force_destroy_bucket = false

  # 기존 Edge의 나머지 필수 변수 추가 필요
}