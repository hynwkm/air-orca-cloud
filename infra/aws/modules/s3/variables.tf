# Root 설정: S3 버킷 이름
variable "bucket_name_prefix" {
  type = string
}

# Root 설정: 환경별 S3 버킷 강제 삭제 여부
variable "force_destroy" {
  type = bool
}
