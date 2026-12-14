locals {
  # Lambda 설정
  lambda_timeout_seconds = 30

  # 프로젝트 경로
  frontend_dir = "${path.root}/../../app"
  build_dir    = "${path.root}/../../build"

  # Cognito 설정을 포함한 프론트엔드 런타임 설정
  frontend_config = jsonencode({
    domain     = module.cognito.domain_url
    clientId   = module.cognito_client.client_id
    issuer     = module.cognito.issuer
    demo       = false
    apiEnabled = true
    callbacks = compact([
      var.domain_name != "" ? "https://${var.domain_name}/" : "",
      "https://${module.cloudfront.domain_name}/"
    ])
  })
}
