# 회원가입, 로그인과 토큰 발급 / 부모 모듈로부터 받는 입력값
# 프로젝트명과 고유 접미사를 합친 리소스 이름.
variable "name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# AWS 서비스의 기본 리전(서울).
variable "aws_region" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 로그인 또는 로그아웃 후 돌아갈 HTTPS 주소 목록.
variable "callback_urls" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = list(string)
}
