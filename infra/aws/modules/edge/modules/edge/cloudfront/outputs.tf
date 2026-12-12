# 콘텐츠 배달 및 OAC / 부모 모듈로 돌려주는 결과


# 배포의 고유 id 받아오는것 
# 상위 모듈로 내보내는 용도
# cloudfront 배포를 관리하기 위한 값
# cloudfront 캐시를 무효화하는 명령어에 사용하기 때문에 없어도 됨
# 상위 edge의 output으로 전달
output "id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cloudfront_distribution.edge.id
}

# (연결)edge/main.tf에서 S3 버킷 정책의 AWS:SourceArn
# CloudFront의 S3 접근 허용
output "arn" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cloudfront_distribution.edge.arn
}

# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
# (연결)Route53/variable.tf의 cloudfront_domain
# (연결)Cognito/variable의 callback_urls 구성에 사용
output "domain_name" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cloudfront_distribution.edge.domain_name
}

# 기존 Route 53 퍼블릭 호스팅 영역의 ID.
# 내부 edge/main.tf->route53 모듈
# route53에서 cloudFront정보를 사용해서 dns Alias 레코드 생성
# (연결)Route 53/variable의 cloudfront_zone
output "hosted_zone_id" {
  # 부모 모듈 또는 터미널로 전달할 실제 결과값.
  value = aws_cloudfront_distribution.edge.hosted_zone_id
}
