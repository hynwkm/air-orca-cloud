# 실제 웹사이트 접속 주소
output "website_url" {
  value = var.domain_name != "" ? "https://${var.domain_name}/" : "https://${module.cloudfront.domain_name}/"
}

# CloudFront 기본 HTTPS 접속 주소
output "cloudfront_url" {
  value = "https://${module.cloudfront.domain_name}/"
}

# CloudFront 캐시 무효화 등 배포 관리에 사용할 ID
output "cloudfront_distribution_id" {
  value = module.cloudfront.id
}

# 프론트엔드 파일이 저장된 S3 버킷 이름
output "bucket_name" {
  value = module.s3.bucket_name
}
