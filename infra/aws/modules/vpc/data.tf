data "aws_availability_zones" "available" {
  #checkov:skip=CKV_AWS_394: 가용 영역을 동적으로 조회하고, 설정한 개수만큼 사용하도록 의도함.
  state = "available"
}
