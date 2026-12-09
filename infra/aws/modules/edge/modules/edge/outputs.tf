# 상단 엣지 전체 조립 / 부모 모듈로 돌려주는 결과
# 사용자에게 안내할 최종 웹사이트 접속 주소.
output "website_url" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = local.website_url
}

# CloudFront 기본 HTTPS 접속 주소.
output "cloudfront_url" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = local.cloudfront_url
}

# CloudFront 배포 ID. 캐시 무효화 등 관리에 사용.
output "cloudfront_distribution_id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = module.cloudfront.id
}

# CloudFront 배포의 ARN. S3 접근 제한 및 협업에 사용.
output "cloudfront_arn" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = module.cloudfront.arn
}

# S3 버킷의 고유한 이름.
output "bucket_name" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = module.s3.bucket_name
}

# Cognito 사용자 풀의 ID.
output "user_pool_id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = module.cognito.user_pool_id
}

output "user_pool_arn" {
  value = module.cognito.user_pool_arn
}


# Cognito 앱 클라이언트 ID. 비밀 키가 아님.
output "client_id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = module.cognito.client_id
}

# API Gateway가 JWT 발급자를 확인할 때 사용할 URL.
output "jwt_issuer" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = module.cognito.issuer
}

# Cognito 관리형 로그인에 접속할 HTTPS 주소.
output "cognito_domain" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = module.cognito.domain_url
}

# 로그인 또는 로그아웃 후 돌아갈 HTTPS 주소 목록.
output "callback_urls" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = local.callback_urls
}

# 로그인 테스트용 웹사이트 주소.
output "login_test_url" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = local.website_url
}
