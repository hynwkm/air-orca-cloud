variable "domain_prefix" {
  description = "Unique Cognito domain prefix"
  type        = string
}

# CloudFront 모듈 출력 및 Root 도메인 설정: Cognito 로그인 허용 URL 구성에 사용
variable "callback_urls" {
  description = "Allowed callback URLs"
  type        = list(string)
}

variable "user_pool_id" {
  description = "Cognito User Pool ID"
  type        = string
}
