# WAS 서브넷마다 별도의 라우팅 테이블을 생성한다.
resource "aws_route_table" "app" {
  for_each = local.subnet_layout
  vpc_id   = aws_vpc.main.id
  tags = {
    Name = "${var.project_name}-private-was-rt-${each.key}"
  }
}

# WAS 서브넷을 해당 가용 영역의 라우팅 테이블에 연결한다.
resource "aws_route_table_association" "app" {
  for_each       = aws_subnet.app
  subnet_id      = each.value.id
  route_table_id = aws_route_table.app[each.key].id
}

# DB 서브넷은 인터넷 기본 경로 없이 VPC 내부 경로만 사용한다.
resource "aws_route_table" "db" {
  for_each = local.subnet_layout
  vpc_id   = aws_vpc.main.id
  tags = {
    Name = "${var.project_name}-private-db-rt-${each.key}"
  }
}

# DB 서브넷을 각 가용 영역의 전용 라우팅 테이블에 연결한다.
resource "aws_route_table_association" "db" {
  for_each       = aws_subnet.db
  subnet_id      = each.value.id
  route_table_id = aws_route_table.db[each.key].id
}
