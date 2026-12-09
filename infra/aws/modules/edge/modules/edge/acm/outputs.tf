# HTTPS 인증서 발급 및 DNS 검증 / 부모 모듈로 돌려주는 결과
# 발급 및 검증을 완료한 ACM 인증서의 ARN(리소스 식별 주소).
output "certificate_arn" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_acm_certificate_validation.web.certificate_arn
}
