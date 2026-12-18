# CloudFront 모듈 입력값: DNS 검증이 완료된 ACM 인증서 ARN
output "certificate_arn" {
  description = "ARN of the validated ACM certificate"
  value       = aws_acm_certificate_validation.web.certificate_arn
}
