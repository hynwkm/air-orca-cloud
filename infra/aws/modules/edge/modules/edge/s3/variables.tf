# 웹페이지 보관 창고 / 부모 모듈로부터 받는 입력값
# S3 버킷의 고유한 이름.
variable "bucket_name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
}

# 버킷 삭제 시 남은 객체까지 강제로 삭제할지 결정.
variable "force_destroy" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = bool
  # 입력하지 않았을 때 사용할 기본값.
  default = false
}
