# ACM 모듈 입력: 기존 Route 53 호스팅 영역 조회 결과
variable "zone_id" {
  description = "ID of the existing Route 53 hosted zone"
  type        = string
}

# Root 변수: 사용자 지정 웹 도메인
variable "domain_name" {
  description = "Custom domain name for the website"
  type        = string
}

# CloudFront 모듈 출력: 배포 도메인
variable "cloudfront_domain" {
  description = "CloudFront distribution domain name"
  type        = string
}

# CloudFront 모듈 출력: 배포 호스팅 영역 ID
variable "cloudfront_zone" {
  description = "CloudFront distribution hosted zone ID"
  type        = string
}
