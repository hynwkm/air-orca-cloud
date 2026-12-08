# NAT 없이 VPC 연결 Lambda가 AWS API를 직접 호출할 때 사용하는 인터페이스 엔드포인트.
# 필요한 서비스만 생성하며 AZ별 ENI에 시간당 비용이 발생한다.
resource "aws_vpc_endpoint" "interface" {
  for_each            = var.interface_endpoints
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.aws_region}.${each.value}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [for k in sort(keys(aws_subnet.app)) : aws_subnet.app[k].id]
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true
  tags = {
    Name = "${var.project_name}-${each.value}-vpce"
  }
}

output "interface_endpoint_ids" {
  description = "AWS API private interface endpoint IDs"
  value       = { for k, v in aws_vpc_endpoint.interface : k => v.id }
}
