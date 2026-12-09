# 회원가입, 로그인과 토큰 발급 / 부모 모듈로 돌려주는 결과
# Cognito 사용자 풀의 ID.
output "user_pool_id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cognito_user_pool.users.id
}

output "user_pool_arn" {
  value = aws_cognito_user_pool.users.arn
}

# Cognito 앱 클라이언트 ID. 비밀 키가 아님.
output "client_id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cognito_user_pool_client.web.id
}

# 사용자 풀의 토큰 발급자 URL. 로그인 도메인과 다름.
output "issuer" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = "https://cognito-idp.${var.aws_region}.amazonaws.com/${aws_cognito_user_pool.users.id}"
}

# Cognito 관리형 로그인 도메인 전체 주소.
output "domain_url" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = "https://${aws_cognito_user_pool_domain.login.domain}.auth.${var.aws_region}.amazoncognito.com"
}
