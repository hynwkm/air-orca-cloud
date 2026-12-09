# 회원가입, 로그인과 토큰 발급 / 실제 리소스와 설정
# 이메일 회원가입/로그인. 실제 사용자의 비밀번호는 TF State에 저장하지 않습니다.
# 회원 정보와 인증 정책을 관리하는 사용자 풀을 만든다.
resource "aws_cognito_user_pool" "users" {
  # 상위 모듈에서 받은 공통 이름에 리소스별 접미사를 붙인다.
  name = "${var.name}-user-pool"
  # Cognito 기능 플랜을 Essentials로 선택한다.
  user_pool_tier = "ESSENTIALS"
  # 이메일을 로그인 식별자로 사용한다.
  username_attributes = ["email"]
  # 이메일 자동 검증을 설정한다.
  auto_verified_attributes = ["email"]
  # 실습을 위해 다중 인증을 끈다(운영에서는 별도 검토).
  mfa_configuration = "OFF"
  # 실습용 풀 삭제 보호를 끈다. 사용자 데이터 삭제에 주의한다.
  deletion_protection = "INACTIVE" # 새 실습 풀만 대상으로 destroy 가능

  # 로그인 식별자의 대소문자 처리 방법.
  username_configuration {
    # 로그인 식별자 대소문자를 구분하지 않는다.
    case_sensitive = false
  }

  # 관리자 생성 전용인지 자체 회원가입도 가능한지 설정.
  admin_create_user_config {
    # false이면 일반 사용자도 직접 회원가입할 수 있다.
    allow_admin_create_user_only = false
  }

  # 비밀번호 복잡도 및 임시 비밀번호 만료 정책.
  password_policy {
    # 비밀번호 최소 글자 수.
    minimum_length = 8
    # 소문자를 포함하도록 요구한다.
    require_lowercase = true
    # 대문자를 포함하도록 요구한다.
    require_uppercase = true
    # 숫자를 포함하도록 요구한다.
    require_numbers = true
    # 특수문자를 포함하도록 요구한다.
    require_symbols = true
    # 관리자가 만든 임시 비밀번호의 유효기간(일).
    temporary_password_validity_days = 7
  }

  # 비밀번호 분실 시 계정 복구 방법.
  account_recovery_setting {
    # 계정 복구에 사용할 인증 수단 및 우선순위.
    recovery_mechanism {
      # 인증된 이메일을 사용해 비밀번호를 복구한다.
      name = "verified_email"
      # 복구 방법의 우선순위(1이 첫 번째).
      priority = 1
    }
  }

  # 인증 이메일 발송 방법.
  email_configuration {
    # Cognito 기본 이메일 발송 기능을 이용한다.
    email_sending_account = "COGNITO_DEFAULT"
  }
}

# 브라우저 SPA: 보안키 없음, Authorization Code + PKCE는 HTML에서 수행.
# 브라우저 웹앱이 사용자 풀과 통신할 앱 클라이언트를 만든다.
resource "aws_cognito_user_pool_client" "web" {
  # Cognito 웹 애플리케이션 클라이언트의 표시 이름.
  name = "airline-web-app"
  # 이 리소스를 연결할 사용자 풀 ID.
  user_pool_id = aws_cognito_user_pool.users.id
  # 브라우저 SPA에는 비밀 키를 안전하게 저장할 수 없으므로 생성하지 않는다.
  generate_secret = false
  # 앱 클라이언트의 OAuth 기능을 활성화한다.
  allowed_oauth_flows_user_pool_client = true
  # Authorization Code 인증 흐름만 허용한다. PKCE는 프런트엔드가 수행한다.
  allowed_oauth_flows = ["code"]
  # OIDC 기본 인증과 이메일 정보 범위를 요청할 수 있게 한다.
  allowed_oauth_scopes = ["openid", "email"]
  # 외부 소셜 로그인 대신 Cognito 사용자 풀을 사용한다.
  supported_identity_providers = ["COGNITO"]
  # 로그인 또는 로그아웃 후 돌아갈 HTTPS 주소 목록.
  callback_urls = var.callback_urls
  # 기본 콜백 주소로 목록의 첫 번째 값을 사용한다.
  default_redirect_uri = var.callback_urls[0]
  # 로그아웃한 뒤 돌아갈 수 있는 URL 목록.
  logout_urls = var.callback_urls
  # SRP 인증 및 갱신 토큰 인증 흐름을 허용한다.
  explicit_auth_flows = ["ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  # 사용자 존재 여부가 인증 오류로 노출되는 것을 줄인다.
  prevent_user_existence_errors = "ENABLED"
  # 토큰 취소 기능을 활성화한다.
  enable_token_revocation = true
  # API 접근용 토큰 유효기간 숫자(아래 단위 설정에 따라 60분).
  access_token_validity = 60
  # 사용자 정보용 ID 토큰 유효기간 숫자(60분).
  id_token_validity = 60
  # 갱신 토큰 유효기간 숫자(5일).
  refresh_token_validity = 5
  # 인증 과정의 세션 유효기간(분).
  auth_session_validity = 3
  # 토큰 유효기간 숫자의 단위를 명시한다.
  token_validity_units {
    # 액세스 토큰 시간 단위를 분으로 정한다.
    access_token = "minutes"
    # ID 토큰 시간 단위를 분으로 정한다.
    id_token = "minutes"
    # 갱신 토큰 시간 단위를 일로 정한다.
    refresh_token = "days"
  }
}

# Cognito 관리형 로그인 화면의 접속 도메인을 만든다.
resource "aws_cognito_user_pool_domain" "login" {
  # 관리형 로그인에 사용할 Cognito 도메인 접두사.
  domain = var.name
  # 이 리소스를 연결할 사용자 풀 ID.
  user_pool_id = aws_cognito_user_pool.users.id
  # 관리형 로그인 화면 버전 2를 사용한다.
  managed_login_version = 2
}

# 콘솔과 달리 API로 만든 앱에는 관리형 로그인 브랜딩을 명시적으로 생성합니다.
# 관리형 로그인 화면의 기본 디자인을 앱 클라이언트에 적용한다.
resource "aws_cognito_managed_login_branding" "web" {
  # 이 리소스를 연결할 사용자 풀 ID.
  user_pool_id = aws_cognito_user_pool.users.id
  # HTML에서 사용할 앱 클라이언트 ID를 전달한다.
  client_id = aws_cognito_user_pool_client.web.id
  # Cognito 기본 제공 디자인을 사용한다.
  use_cognito_provided_values = true
  # Terraform이 먼저 완료해야 하는 리소스 또는 모듈을 명시한다.
  depends_on = [aws_cognito_user_pool_domain.login]
}
