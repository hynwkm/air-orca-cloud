# 상단 엣지 전체 조립 / 부모 모듈로부터 받는 입력값
# AWS 서비스의 기본 리전(서울).
variable "aws_region" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 리소스 이름 앞에 붙일 프로젝트 이름.
variable "project_name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
variable "domain_name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 기존 Route 53 퍼블릭 호스팅 영역의 ID.
variable "hosted_zone_id" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 팀원이 만든 API Gateway 호스트명(https://와 경로 제외).
variable "api_origin_domain" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# API stage 경로. 예: /prod. 기본 stage라면 빈 문자열.
variable "api_origin_path" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 팀장이 만든 CloudFront용 WAF Web ACL의 ARN.
variable "waf_web_acl_arn" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# S3 삭제 시 내부 파일과 버전까지 삭제할지 결정하는 안전 옵션.
variable "force_destroy_bucket" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = bool
}
