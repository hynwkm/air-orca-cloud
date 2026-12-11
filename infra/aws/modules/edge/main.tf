
# 사용자 지정 도메인이 있을 때만 DNS 레코드 생성
module "route53" {
  count  = local.custom_domain ? 1 : 0
  source = "./route53"

  zone_id           = var.hosted_zone_id
  domain_name       = var.domain_name
  cloudfront_domain = module.cloudfront.domain_name
  cloudfront_zone   = module.cloudfront.hosted_zone_id
}


