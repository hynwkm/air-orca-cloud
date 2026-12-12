data "aws_region" "current" {}

# API Gateway 모듈: Cognito 사용자 풀 인증 설정에 사용
output "user_pool_arn" {
  value = aws_cognito_user_pool.users.arn
}

output "user_pool_id" {
  value = aws_cognito_user_pool.users.id
}

# S3 모듈: JWT 토큰 발급자 검증에 사용
output "issuer" {
  value = "https://cognito-idp.${data.aws_region.current.region}.amazonaws.com/${aws_cognito_user_pool.users.id}"
}

# S3 모듈: Cognito 관리형 로그인 연결에 사용
output "domain_url" {
  value = "https://${aws_cognito_user_pool_domain.login.domain}.auth.${data.aws_region.current.region}.amazoncognito.com"
}
