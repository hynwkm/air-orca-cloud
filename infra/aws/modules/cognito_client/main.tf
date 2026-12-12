# 브라우저 SPA용 앱 클라이언트
resource "aws_cognito_user_pool_client" "web" {
  name         = "${var.domain_prefix}-web-app"
  user_pool_id = var.user_pool_id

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


# 관리형 로그인 화면에 기본 Cognito 브랜딩을 적용한다.
resource "aws_cognito_managed_login_branding" "web" {
  user_pool_id                = var.user_pool_id
  client_id                   = aws_cognito_user_pool_client.web.id
  use_cognito_provided_values = true

}
