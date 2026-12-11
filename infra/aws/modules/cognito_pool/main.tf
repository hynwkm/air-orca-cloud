# 이메일 기반 회원가입 및 사용자 인증 정책
resource "aws_cognito_user_pool" "users" {
  name           = "${var.project_name}-user-pool"
  user_pool_tier = "ESSENTIALS"


  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  # 이메일 로그인 시 대소문자를 구분하지 않는다.
  username_configuration {
    case_sensitive = false
  }

  # 일반 사용자의 직접 회원가입을 허용한다.
  admin_create_user_config {
    allow_admin_create_user_only = false
  }

  password_policy {
    minimum_length                   = var.password_policy.minimum_length
    require_lowercase                = var.password_policy.require_lowercase
    require_uppercase                = var.password_policy.require_uppercase
    require_numbers                  = var.password_policy.require_numbers
    require_symbols                  = var.password_policy.require_symbols
    temporary_password_validity_days = 7
  }

  # 이메일을 계정 복구 수단으로 사용한다.
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  # Cognito 기본 이메일 발송 기능을 사용한다.
  email_configuration {
    email_sending_account = "COGNITO_DEFAULT"
  }
}

# Cognito 관리형 로그인 도메인
resource "aws_cognito_user_pool_domain" "login" {
  domain                = var.domain_prefix
  user_pool_id          = aws_cognito_user_pool.users.id
  managed_login_version = 2
}

# 관리형 로그인 화면에 기본 Cognito 브랜딩을 적용한다.
resource "aws_cognito_managed_login_branding" "web" {
  user_pool_id                = aws_cognito_user_pool.users.id
  client_id                   = aws_cognito_user_pool_client.web.id
  use_cognito_provided_values = true

  depends_on = [aws_cognito_user_pool_domain.login]
}
