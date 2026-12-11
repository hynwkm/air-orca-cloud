# HTTPS 인증서 요청
resource "aws_acm_certificate" "web" {
  domain_name       = var.domain_name
  validation_method = "DNS"
  key_algorithm     = "RSA_2048"

  lifecycle {
    create_before_destroy = true
  }
}

# ACM DNS 검증 레코드 등록
resource "aws_route53_record" "validation" {
  zone_id = var.zone_id

  name    = one(aws_acm_certificate.web.domain_validation_options).resource_record_name
  type    = one(aws_acm_certificate.web.domain_validation_options).resource_record_type
  records = [one(aws_acm_certificate.web.domain_validation_options).resource_record_value]

  ttl = 60

  # 기존 ACM 검증 레코드가 이미 존재하는 경우에만 덮어쓰도록 주의
  allow_overwrite = true
}

# DNS 검증 완료까지 대기
resource "aws_acm_certificate_validation" "web" {
  certificate_arn         = aws_acm_certificate.web.arn
  validation_record_fqdns = [aws_route53_record.validation.fqdn]
}
