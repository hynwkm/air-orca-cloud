# 공통 VPC 모듈의 서브넷을 사용한다. Subnet Group은 DB 모듈에서 관리한다.
resource "aws_db_subnet_group" "db" {
  name       = "air-orca-db-subnets"
  subnet_ids = var.private_db_subnet_ids
}
