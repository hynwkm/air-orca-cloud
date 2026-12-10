# 임시 서브넷 설정 / 네트워크 파트에서 준비 완료될 경우 변경
resource "aws_vpc" "main" {

  #checkov:skip=CKV2_AWS_11:Flow logs excluded from standalone DB lab
  #checkov:skip=CKV2_AWS_12:Default security group hardening deferred to network integration

  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  tags                 = { Name = "air-orca-vpc" }
}

# Writer 서브넷
resource "aws_subnet" "a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.21.0/24"
  availability_zone = "ap-northeast-2a"
  tags              = { Name = "air-orca-db-a" }
}

# Reader 서브넷
resource "aws_subnet" "c" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.22.0/24"
  availability_zone = "ap-northeast-2c"
  tags              = { Name = "air-orca-db-c" }
}

# Aurora가 사용할 두 서브넷 그룹 설정
resource "aws_db_subnet_group" "db" {
  name       = "air-orca-db-subnets"
  subnet_ids = [aws_subnet.a.id, aws_subnet.c.id]
}

resource "aws_security_group" "db" {
  name        = "air-orca-db"
  vpc_id      = aws_vpc.main.id
  description = "Security group for Aurora MySQL and RDS Proxy"

  # Aurora가 받는 MySQL 연결
  ingress {
    protocol    = "tcp"
    from_port   = 3306
    to_port     = 3306
    self        = true
    description = "Allow inbound MySQL connections"
  }

  # CloudShell이 Aurora로 보내는 MySQL 연결 / DB 임시 접속용
  egress {
    protocol    = "tcp"
    from_port   = 3306
    to_port     = 3306
    self        = true
    description = "Allow outbound MySQL connections"
  }
}
