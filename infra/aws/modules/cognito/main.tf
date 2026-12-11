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

# 브라우저 SPA용 앱 클라이언트
resource "aws_cognito_user_pool_client" "web" {
  name         = "${var.domain_prefix}-web-app"
  user_pool_id = aws_cognito_user_pool.users.id

  # 브라우저에 클라이언트 비밀 키를 저장하지 않는다.
  generate_secret = false

  # Authorization Code 흐름을 사용하며 PKCE는 프런트엔드에서 처리한다.
  allowed_oauth_flows_user_pool_client = true
  allowed_oauth_flows                  = ["code"]
  allowed_oauth_scopes                 = ["openid", "email"]
  supported_identity_providers         = ["COGNITO"]

  callback_urls        = var.callback_urls
  default_redirect_uri = var.callback_urls[0]
  logout_urls          = var.callback_urls

  # SRP 인증과 갱신 토큰 인증을 허용한다.
  explicit_auth_flows = [
    "ALLOW_USER_SRP_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH"
  ]

  prevent_user_existence_errors = "ENABLED"
  enable_token_revocation       = true

  access_token_validity  = 60
  id_token_validity      = 60
  refresh_token_validity = 5
  auth_session_validity  = 3

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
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
