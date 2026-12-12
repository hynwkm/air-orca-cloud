# 기존 호스팅 영역에 CloudFront 연결용 A 및 AAAA Alias 레코드를 등록한다.
resource "aws_route53_record" "web" {
  allow_overwrite = true
  for_each        = toset(["A", "AAAA"])

  zone_id = var.zone_id
  name    = var.domain_name
  type    = each.value

  alias {
    name                   = var.cloudfront_domain
    zone_id                = var.cloudfront_zone
    evaluate_target_health = false
  }
}
