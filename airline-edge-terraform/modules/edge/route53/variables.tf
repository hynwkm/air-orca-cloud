# 기존 DNS 영역에 웹 주소 연결 / 부모 모듈로부터 받는 입력값
# 이미 존재하는 Route 53 호스팅 영역 ID.
variable "zone_id" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
variable "domain_name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# CloudFront가 발급한 기본 배포 도메인.
variable "cloudfront_domain" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# CloudFront 별칭 레코드 생성에 필요한 대상 호스팅 영역 ID.
variable "cloudfront_zone" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}
