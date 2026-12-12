# cloudfront main.tf에 oac이름과 cloudfront 배포 설명을 지정하기 위해 사용
# output의 id안쓸거면 삭제해도됨
variable "name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# CloudFront가 접속할 S3 리전별 REST 엔드포인트 주소.
# cloudfront가 홈페이지 파일을 가저올 s3버킷의 주소를 알기위해 사용
# s3/output의 tfregional_domain_name에 사용
variable "s3_domain" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
# cloudfront에 사용자 지정 도메인과 https 설정을 적용하기 위해 사용
# 내가 구매한 도매인 직접입력
variable "domain_name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 발급 및 검증을 완료한 ACM 인증서의 ARN(리소스 식별 주소).
# (연결)acm/output.tf에서 certificate_arn가저옴
# 사용자 지정 도메인을 https로 접속할 수 있도록 인증서를 적용하기 위해사용
variable "certificate_arn" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# API Gateway 호스트명(https://와 경로 제외).
# api_gateway/output.tf에서 api_origin_domain 자동참조
# 항공편 조회 및 예약 요청을  어느 API gateway로 보낼지 지정하기 위해
variable "api_origin_domain" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# API stage 경로. 예: /prod. 기본 stage라면 빈 문자열.
# api_gateway/output.tf에서 api_gateway_stage_name 자동참조
# api gateway의 어떤 stage로 요청을 보낼지 지정하기 위해
variable "api_origin_path" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# CloudFront용 WAF Web ACL의 ARN.
# WAF/main.tf파일에 web_acl_arn 자동참조
variable "waf_web_acl_arn" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}
