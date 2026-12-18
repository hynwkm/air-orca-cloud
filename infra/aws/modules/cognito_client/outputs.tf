# S3 모듈: 프론트엔드 로그인 설정에 사용
output "client_id" {
  value = aws_cognito_user_pool_client.web.id
}
