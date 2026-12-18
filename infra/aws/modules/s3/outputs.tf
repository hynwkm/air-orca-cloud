# 웹페이지 보관 창고 / 부모 모듈로 돌려주는 결과
# S3 버킷의 고유한 이름.
output "bucket_name" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_s3_bucket.frontend.id
}

# S3 버킷 ARN. 버킷 정책에서 접근 대상 지정에 사용.
output "bucket_arn" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_s3_bucket.frontend.arn
}

# S3 리전별 REST 엔드포인트. CloudFront 원본에 전달.
output "regional_domain_name" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_s3_bucket.frontend.bucket_regional_domain_name
}
