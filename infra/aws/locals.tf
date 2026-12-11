locals {
  # Lambda 설정
  lambda_timeout_seconds = 30

  # 프로젝트 경로
  frontend_dir = "${path.root}/../../app"
  build_dir    = "${path.root}/../../build"

  # Cognito 설정을 포함한 프론트엔드 런타임 설정
  frontend_config = jsonencode({
    cognito_domain = module.cognito.domain_url
    client_id      = module.cognito_client.client_id
    issuer         = module.cognito.issuer
  })
}
