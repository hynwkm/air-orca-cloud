# CloudFront 배포 ID
output "id" {
  value = aws_cloudfront_distribution.edge.id
}

# S3 버킷 정책: CloudFront 접근 허용 설정에 사용
output "arn" {
  value = aws_cloudfront_distribution.edge.arn
}

# Route 53 및 Cognito 모듈: 사용자 접속 도메인 설정에 사용
output "domain_name" {
  value = aws_cloudfront_distribution.edge.domain_name
}

# Route 53 모듈: CloudFront DNS Alias 레코드 생성에 사용
output "hosted_zone_id" {
  value = aws_cloudfront_distribution.edge.hosted_zone_id
}
