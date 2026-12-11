data "aws_region" "current" {}
resource "aws_vpc_endpoint" "interface" {
  for_each            = var.interface_endpoints
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${data.aws_region.current.region}.${each.value}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [for k in sort(keys(aws_subnet.app)) : aws_subnet.app[k].id]
  security_group_ids  = [aws_security_group.endpoint.id]
  private_dns_enabled = true
  tags = {
    Name = "${var.project_name}-${each.value}-vpce"
  }
}

