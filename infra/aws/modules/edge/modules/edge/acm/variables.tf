# ACM 인증서를 생성하기 위해 상위 Edge 모듈에서 필요한 정보를 입력받는 파일
# HTTPS 인증서 발급 및 DNS 검증 / 부모 모듈로부터 받는 입력값
# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.

# 직접 설정
# 내가 구매한 도메인 이름
variable "domain_name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 복사 후 직접 설정
# route53의 내가 입력한 도메인의 호스팅 id
# 내가 구매한 도메인의 호스팅 id
variable "zone_id" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}
