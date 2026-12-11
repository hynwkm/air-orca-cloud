locals {
  # 프로젝트명과 랜덤 접미사를 조합한 고유 리소스 이름
  name = "${var.project_name}-${random_id.suffix.hex}"

  # 사용자 지정 도메인 입력 여부
  custom_domain = var.domain_name != ""

  # Cognito 로그인에 허용할 콜백 URL 목록
  callback_urls = distinct([
    var.domain_name != "" ? "https://${var.domain_name}/" : "https://${module.cloudfront.domain_name}/",
    "https://${module.cloudfront.domain_name}/"
  ])

  # Cognito 설정을 반영한 프론트엔드 HTML
  frontend_html = templatefile("${path.module}/frontend/index.html.tftpl", {
    cognito_domain = module.cognito.domain_url
    client_id      = module.cognito.client_id
    issuer         = module.cognito.issuer
    callback_urls  = local.callback_urls
    api_enabled    = var.api_origin_domain != ""
  })
}
