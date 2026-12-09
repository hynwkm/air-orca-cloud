# HTTPS 인증서 발급 및 DNS 검증 / 실제 리소스와 설정
# 이 모듈에는 us-east-1 provider가 전달됩니다. 도메인 소유권 DNS 검증.
# HTTPS 통신에 필요한 인증서를 ACM에 요청한다.
resource "aws_acm_certificate" "web" {
  # 인증서를 발급받을 사용자 지정 도메인.
  domain_name = var.domain_name
  # 도메인 소유권을 DNS 레코드로 확인한다.
  validation_method = "DNS"
  # 인증서 키 알고리즘을 RSA 2048비트로 선택한다.
  key_algorithm = "RSA_2048"
  # 리소스를 교체할 때의 순서를 지정한다.
  lifecycle {
    # 인증서 교체 시 새 인증서를 먼저 생성하도록 한다.
    create_before_destroy = true
  }
}

# 단일 도메인 인증서이므로 검증 레코드도 하나입니다.
# 기존 DNS 호스팅 영역에 필요한 레코드를 등록한다.
resource "aws_route53_record" "validation" {
  # 이미 존재하는 Route 53 호스팅 영역 ID.
  zone_id = var.zone_id
  # ACM이 반환한 단일 DNS 검증 레코드 이름을 가져온다.
  name = one(aws_acm_certificate.web.domain_validation_options).resource_record_name
  # ACM이 지정한 DNS 검증 레코드 유형(CNAME)을 가져온다.
  type = one(aws_acm_certificate.web.domain_validation_options).resource_record_type
  # ACM이 요구한 DNS 검증값을 레코드에 넣는다.
  records = [one(aws_acm_certificate.web.domain_validation_options).resource_record_value]
  # DNS 레코드 캐시 유지 시간(초).
  ttl = 60
  # 기존 ACM 검증용 CNAME이 있으면 갱신하여 중복 생성 오류를 방지한다.
  # 적용 전 본인 프로젝트의 레코드인지, ACM 검증값이 일치하는지 확인한다.
  allow_overwrite = true
}

# DNS 검증이 완료되어 인증서가 사용 가능한 상태가 될 때까지 확인한다.
resource "aws_acm_certificate_validation" "web" {
  # DNS 검증을 기다릴 ACM 인증서의 ARN.
  certificate_arn = aws_acm_certificate.web.arn
  # 검증에 사용할 DNS 레코드의 전체 이름 목록.
  validation_record_fqdns = [aws_route53_record.validation.fqdn]
}
