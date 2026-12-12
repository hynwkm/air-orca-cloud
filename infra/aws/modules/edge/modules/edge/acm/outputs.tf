# HTTPS 인증서 발급 및 DNS 검증 / 부모 모듈로 돌려주는 결과
# 발급 및 검증을 완료한 ACM 인증서의 ARN(리소스 식별 주소).

# cloudfront varialbes.tf
# cloudfront에 연결 해서 인증서의 고유 식별번호를 전달받음
output "certificate_arn" {
  # 검증이 완료된 인증서의 ARN을 부모 모듈 전달
  value = aws_acm_certificate_validation.web.certificate_arn
}
# acm에서 전달한 인증서 ARN을 CloudFront 모듈의 certificate_arn 변수로 입력받음