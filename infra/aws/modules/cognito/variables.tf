# Root 설정: Cognito 관리형 로그인 도메인에 사용할 고유 접두사
variable "project_name" {
  description = "Project name"
  type        = string
}

variable "domain_prefix" {
  description = "Unique Cognito domain prefix"
  type        = string
}

# CloudFront 모듈 출력 및 Root 도메인 설정: Cognito 로그인 허용 URL 구성에 사용
variable "callback_urls" {
  description = "Allowed callback URLs"
  type        = list(string)
}


variable "password_policy" {
  description = "Password policy configuration"
  type = object({
    minimum_length    = number
    require_lowercase = bool
    require_uppercase = bool
    require_numbers   = bool
    require_symbols   = bool
  })
}
