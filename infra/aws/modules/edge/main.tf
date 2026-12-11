# 리소스 이름 충돌 방지를 위한 고유 접미사 생성
resource "random_id" "suffix" {
  byte_length = 4
}

# 프론트엔드 정적 파일을 저장할 S3 버킷
module "s3" {
  source = "./s3"

  bucket_name   = "${local.name}-frontend"
  force_destroy = var.force_destroy_bucket
}



# CloudFront 배포 모듈
# [기존 CloudFront 모듈 설정 위치]

# CloudFront에서만 S3 객체에 접근하도록 버킷 정책 적용
resource "aws_s3_bucket_policy" "cloudfront" {
  bucket = module.s3.bucket_name
  policy = data.aws_iam_policy_document.s3_access.json
}

# 사용자 지정 도메인이 있을 때만 DNS 레코드 생성
module "route53" {
  count  = local.custom_domain ? 1 : 0
  source = "./route53"

  zone_id           = var.hosted_zone_id
  domain_name       = var.domain_name
  cloudfront_domain = module.cloudfront.domain_name
  cloudfront_zone   = module.cloudfront.hosted_zone_id
}

# Cognito 로그인 설정이 반영된 프론트엔드 HTML 업로드
resource "aws_s3_object" "index" {
  bucket = module.s3.bucket_name
  key    = "index.html"

  content      = local.frontend_html
  source_hash  = sha256(local.frontend_html)
  content_type = "text/html; charset=utf-8"

  cache_control = "no-cache, no-store, must-revalidate"
}
