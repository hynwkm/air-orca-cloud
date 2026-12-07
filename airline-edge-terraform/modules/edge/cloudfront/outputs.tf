# 콘텐츠 배달 및 OAC / 부모 모듈로 돌려주는 결과
# CloudFront 배포의 고유 ID.
output "id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cloudfront_distribution.edge.id
}

# CloudFront 배포의 ARN.
output "arn" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cloudfront_distribution.edge.arn
}

# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
output "domain_name" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cloudfront_distribution.edge.domain_name
}

# 기존 Route 53 퍼블릭 호스팅 영역의 ID.
output "hosted_zone_id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cloudfront_distribution.edge.hosted_zone_id
}
