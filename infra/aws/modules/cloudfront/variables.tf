# Root 설정: 프로젝트 이름
variable "project_name" {
  type = string
}

# Root 설정: 사용자 지정 도메인 설정
variable "domain_name" {
  type = string
}

# S3 모듈 출력: CloudFront S3 Origin 설정에 사용
variable "s3_domain" {
  type = string
}

# API Gateway 모듈 출력: CloudFront API Origin 설정에 사용
variable "api_origin_domain" {
  type = string
}

# API Gateway 모듈 출력: CloudFront API Origin 경로 설정에 사용
variable "api_origin_path" {
  type = string
}

# ACM 모듈 출력: CloudFront HTTPS 인증서 설정에 사용
variable "certificate_arn" {
  type = string
}

# WAF 모듈 출력: CloudFront Web ACL 연결에 사용
variable "waf_web_acl_arn" {
  type = string
}
