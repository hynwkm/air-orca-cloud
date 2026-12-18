# Root 설정: Cognito 관리형 로그인 도메인에 사용할 고유 접두사
variable "project_name" {
  description = "Project name"
  type        = string
}

variable "domain_prefix" {
  description = "Unique Cognito domain prefix"
  type        = string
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


# Cognito 회원가입 자동 승인 Lambda ARN
variable "pre_sign_up_lambda_arn" {
  description = "ARN of the Cognito Pre Sign-up Lambda function"
  type        = string
}