# 기존 DNS 영역에 웹 주소 연결 / 부모 모듈로 돌려주는 결과
# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
# route53 에서 내가 
output "domain_name" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = var.domain_name
}
