# 콘텐츠 배달 및 OAC / 부모 모듈로부터 받는 입력값
# 프로젝트명과 고유 접미사를 합친 리소스 이름.
variable "name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# CloudFront가 접속할 S3 리전별 REST 엔드포인트 주소.
variable "s3_domain" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
variable "domain_name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 발급 및 검증을 완료한 ACM 인증서의 ARN(리소스 식별 주소).
variable "certificate_arn" {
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
