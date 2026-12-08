# Aurora 클러스터를 두 AZ에 배치할 때 사용하는 DB 서브넷 그룹.
# DB 담당 Terraform이 이미 관리하는 경우 false로 두고 서브넷 ID만 전달한다.
resource "aws_db_subnet_group" "main" {
  count      = var.create_db_subnet_group ? 1 : 0
  name       = "${var.project_name}-db-subnets"
  subnet_ids = [for k in sort(keys(aws_subnet.db)) : aws_subnet.db[k].id]
  tags = {
    Name = "${var.project_name}-db-subnets"
  }
}

output "db_subnet_group_name" {
  value = var.create_db_subnet_group ? aws_db_subnet_group.main[0].name : null
}
