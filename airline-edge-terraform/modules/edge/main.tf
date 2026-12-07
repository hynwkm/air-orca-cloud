# 핵심 조립 모듈: 5개 서비스 연결, S3 접근 정책, HTML 업로드를 담당한다.
# 기존 콘솔 리소스와 이름이 충돌하지 않도록 고유 접미사를 생성합니다.
# 리소스 이름이 다른 실습과 겹치지 않도록 랜덤 값을 한 번 생성한다.
resource "random_id" "suffix" {
  # 랜덤 값의 바이트 길이. 4바이트는 16진수 8글자가 된다.
  byte_length = 4
}

# 모듈 내부에서 재사용할 계산된 값들을 정의한다.
locals {
  # 프로젝트명과 무작위 접미사를 조합해 고유 이름을 만든다.
  name = "${var.project_name}-${random_id.suffix.hex}"
  # 도메인 입력 여부를 참/거짓으로 계산한다.
  custom_domain = var.domain_name != ""
}

# S3 저장소 모듈을 호출한다.
module "s3" {
  # 호출할 로컬 Terraform 모듈의 상대 경로.
  source = "./s3"
  # S3 버킷의 고유한 이름.
  bucket_name = "${local.name}-frontend"
  # 버킷 삭제 시 남은 객체까지 강제로 삭제할지 결정.
  force_destroy = var.force_destroy_bucket
}

# ACM 모듈은 기존 퍼블릭 Route 53 영역에 DNS 검증 레코드를 생성합니다.
# 도메인이 있을 때만 인증서 발급 모듈을 호출한다.
module "acm" {
  # 조건에 따라 모듈을 1개 만들거나 아예 만들지 않는다.
  count = local.custom_domain ? 1 : 0
  # 호출할 로컬 Terraform 모듈의 상대 경로.
  source = "./acm"
  # 루트에서 설정한 AWS Provider를 하위 모듈에 전달한다.
  providers = {
    # 이 ACM 모듈의 기본 AWS Provider를 버지니아 북부로 지정한다.
    aws = aws.virginia
  }
  # 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
  domain_name = var.domain_name
  # 이미 존재하는 Route 53 호스팅 영역 ID.
  zone_id = var.hosted_zone_id
}

# S3 주소와 인증서 등을 받아 CDN 모듈을 호출한다.
module "cloudfront" {
  # 호출할 로컬 Terraform 모듈의 상대 경로.
  source = "./cloudfront"
  # 프로젝트명과 고유 접미사를 조합한 리소스 이름을 전달한다.
  name = local.name
  # CloudFront가 접속할 S3 리전별 REST 엔드포인트 주소.
  s3_domain = module.s3.regional_domain_name
  # 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
  domain_name = var.domain_name
  # 검증 완료 인증서 ARN을 전달한다. 도메인이 없으면 null로 생략한다.
  certificate_arn = local.custom_domain ? module.acm[0].certificate_arn : null
  # 팀원이 만든 API Gateway 호스트명(https://와 경로 제외).
  api_origin_domain = var.api_origin_domain
  # API stage 경로. 예: /prod. 기본 stage라면 빈 문자열.
  api_origin_path = var.api_origin_path
  # 팀장이 만든 CloudFront용 WAF Web ACL의 ARN.
  waf_web_acl_arn = var.waf_web_acl_arn
}

# OAC 정책은 두 모듈 생성 후 연결: S3 ↔ CloudFront 순환 참조 방지.
# S3 접근을 지정된 CloudFront 배포로 제한하는 정책 JSON을 계산한다. IAM 역할 생성은 아니다.
data "aws_iam_policy_document" "s3_access" {
  # 접근 권한 정책의 한 문장(누가 어떤 행동을 어디에 할 수 있는지).
  statement {
    # 정책 문장을 알아보기 위한 이름.
    sid = "AllowOnlyThisCloudFrontDistribution"
    # 허용할 AWS API 작업. 여기서는 객체 읽기만 허용한다.
    actions = ["s3:GetObject"]
    # 권한이 적용되는 S3 버킷 내부 객체 경로.
    resources = ["${module.s3.bucket_arn}/*"]
    # 권한을 받을 주체를 지정한다.
    principals {
      # 권한을 받는 주체가 AWS 서비스임을 지정한다.
      type = "Service"
      # 권한을 받는 AWS 서비스 이름.
      identifiers = ["cloudfront.amazonaws.com"]
    }
    # 권한을 허용할 추가 조건을 지정한다.
    condition {
      # 정책 조건 비교 방식. 문자열이 같은지 검사한다.
      test = "StringEquals"
      # 조건에서 비교할 AWS 요청 속성.
      variable = "AWS:SourceArn"
      # 허용할 CloudFront 배포 ARN. 다른 배포는 이 조건을 만족하지 못한다.
      values = [module.cloudfront.arn]
    }
  }
}

# 위에서 만든 접근 정책을 S3 버킷에 실제로 적용한다.
resource "aws_s3_bucket_policy" "cloudfront" {
  # 설정을 적용하거나 파일을 올릴 S3 버킷 이름/ID.
  bucket = module.s3.bucket_name
  # 계산된 정책 JSON을 연결한다.
  policy = data.aws_iam_policy_document.s3_access.json
  # Terraform이 먼저 완료해야 하는 리소스 또는 모듈을 명시한다.
  depends_on = [module.s3]
}

# 사용자 지정 도메인이 있을 때만 DNS 연결 모듈을 호출한다.
module "route53" {
  # 조건에 따라 모듈을 1개 만들거나 아예 만들지 않는다.
  count = local.custom_domain ? 1 : 0
  # 호출할 로컬 Terraform 모듈의 상대 경로.
  source = "./route53"
  # 이미 존재하는 Route 53 호스팅 영역 ID.
  zone_id = var.hosted_zone_id
  # 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
  domain_name = var.domain_name
  # CloudFront가 발급한 기본 배포 도메인.
  cloudfront_domain = module.cloudfront.domain_name
  # CloudFront 별칭 레코드 생성에 필요한 대상 호스팅 영역 ID.
  cloudfront_zone = module.cloudfront.hosted_zone_id
}

# 모듈 내부에서 재사용할 계산된 값들을 정의한다.
locals {
  # CloudFront 기본 도메인에 HTTPS와 끝 슬래시를 붙인다.
  cloudfront_url = "https://${module.cloudfront.domain_name}/"
  # 사용자 지정 도메인이 있으면 사용하고, 없으면 기본 CloudFront URL을 사용한다.
  website_url = local.custom_domain ? "https://${var.domain_name}/" : local.cloudfront_url
  # 두 웹 주소를 목록으로 만든 뒤 distinct로 중복을 제거한다.
  callback_urls = distinct([local.website_url, local.cloudfront_url])
}

# 웹사이트 주소를 콜백 URL로 전달해 인증 모듈을 호출한다.
module "cognito" {
  # 호출할 로컬 Terraform 모듈의 상대 경로.
  source = "./cognito"
  # 프로젝트명과 고유 접미사를 조합한 리소스 이름을 전달한다.
  name = local.name
  # AWS 서비스의 기본 리전(서울).
  aws_region = var.aws_region
  # 허용된 로그인 반환 주소 목록을 전달한다.
  callback_urls = local.callback_urls
}

# 기존 HTML의 수동 입력값을 새 리소스의 실제 출력값으로 자동 치환합니다.
# 모듈 내부에서 재사용할 계산된 값들을 정의한다.
locals {
  # HTML 템플릿을 읽고 아래 5개 값을 실제 생성된 리소스 정보로 치환한다.
  frontend_html = templatefile("${path.module}/frontend/index.html.tftpl", {
    # HTML에서 사용할 로그인 도메인 값을 전달한다.
    cognito_domain = module.cognito.domain_url
    # HTML에서 사용할 앱 클라이언트 ID를 전달한다.
    client_id = module.cognito.client_id
    # HTML에서 비교할 JWT 발급자 주소를 전달한다.
    issuer = module.cognito.issuer
    # 허용된 로그인 반환 주소 목록을 전달한다.
    callback_urls = local.callback_urls
    # API 원본 주소가 입력됐는지 참/거짓으로 전달한다.
    api_enabled = var.api_origin_domain != ""
  })
}

# 완성한 HTML을 S3 버킷에 객체로 업로드한다.
resource "aws_s3_object" "index" {
  # 설정을 적용하거나 파일을 올릴 S3 버킷 이름/ID.
  bucket = module.s3.bucket_name
  # S3에 저장할 객체 이름.
  key = "index.html"
  # 템플릿을 변환한 HTML 문자열을 객체 내용으로 사용한다.
  content = local.frontend_html
  # HTML 내용의 SHA-256 해시. 수정 여부를 감지하는 데 사용한다.
  source_hash = sha256(local.frontend_html)
  # 브라우저가 UTF-8 HTML 문서로 해석하도록 지정한다.
  content_type = "text/html; charset=utf-8"
  # HTML을 저장하거나 재사용하지 않도록 요청하는 응답 헤더. CloudFront 실제 캐시는 캐시 정책에도 영향을 받는다.
  cache_control = "no-cache, no-store, must-revalidate"
  # Terraform이 먼저 완료해야 하는 리소스 또는 모듈을 명시한다.
  depends_on = [aws_s3_bucket_policy.cloudfront, module.cognito]
}
