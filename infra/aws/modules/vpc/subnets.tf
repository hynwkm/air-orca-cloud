# Lambda의 VPC 네트워크 인터페이스 등 업무 처리 계층에 사용할 서브넷.
resource "aws_subnet" "app" {
  for_each                = local.subnet_layout
  vpc_id                  = aws_vpc.main.id
  availability_zone       = each.value.az
  cidr_block              = each.value.app_cidr
  map_public_ip_on_launch = false
  tags = {
    Name = "${var.project_name}-private-was-${each.key}"
    Tier = "app"
  }
}

# Aurora Writer/Reader 및 RDS Proxy 배치에 사용할 프라이빗 DB 서브넷.
resource "aws_subnet" "db" {
  for_each                = local.subnet_layout
  vpc_id                  = aws_vpc.main.id
  availability_zone       = each.value.az
  cidr_block              = each.value.db_cidr
  map_public_ip_on_launch = false
  tags = {
    Name = "${var.project_name}-private-db-${each.key}"
    Tier = "db"
  }
}
