# Root 설정: HTTPS 인증서를 발급받을 사용자 지정 도메인
variable "domain_name" {
  description = "Custom domain name for the ACM certificate"
  type        = string
}

# Route53 모듈 출력: DNS 검증에 사용할 호스팅 영역 ID
variable "zone_id" {
  description = "Route 53 hosted zone ID for DNS validation"
  type        = string
}
