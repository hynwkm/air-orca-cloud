# 팀원들이 Lambda, RDS Proxy, Aurora 등의 리소스에서 참조할 VPC ID.
output "vpc_id" {
  value = aws_vpc.main.id
}

# 온프레미스와 주소 대역 및 VPN 경로를 협의할 때 사용할 CIDR.
output "vpc_cidr" {
  value = aws_vpc.main.cidr_block
}

# Lambda 담당자에게 전달할 WAS 서브넷 ID 목록.
output "private_app_subnet_ids" {
  value = [for k in sort(keys(aws_subnet.app)) : aws_subnet.app[k].id]
}

# DB 담당자에게 전달할 DB 서브넷 ID 목록.
output "private_db_subnet_ids" {
  value = [for k in sort(keys(aws_subnet.db)) : aws_subnet.db[k].id]
}

# VPN 및 추가 라우팅 설정 시 참조할 라우팅 테이블 ID.
output "route_table_ids" {
  value = {
    app = { for k, v in aws_route_table.app : k => v.id }
    db  = { for k, v in aws_route_table.db : k => v.id }
  }
}

# 다른 Terraform 프로젝트로 전달하기 위한 통합 네트워크 정보.
output "network_config" {
  value = {
    vpc_id                      = aws_vpc.main.id
    vpc_cidr                    = aws_vpc.main.cidr_block
    availability_zones          = [for k in sort(keys(var.subnet_layout)) : var.subnet_layout[k].az]
    private_app_subnet_ids      = [for k in sort(keys(aws_subnet.app)) : aws_subnet.app[k].id]
    private_db_subnet_ids       = [for k in sort(keys(aws_subnet.db)) : aws_subnet.db[k].id]
    app_route_table_ids         = { for k, v in aws_route_table.app : k => v.id }
    db_route_table_ids          = { for k, v in aws_route_table.db : k => v.id }
    lambda_security_group_id    = aws_security_group.lambda.id
    rds_proxy_security_group_id = aws_security_group.rds_proxy.id
    aurora_security_group_id    = aws_security_group.aurora.id
    endpoint_security_group_id  = aws_security_group.endpoint.id
    db_subnet_group_name        = var.create_db_subnet_group ? aws_db_subnet_group.main[0].name : null
    interface_endpoint_ids      = { for k, v in aws_vpc_endpoint.interface : k => v.id }
    vpn_connection_id           = var.enable_vpn ? aws_vpn_connection.onprem[0].id : null
  }
}
# Lambda 담당자가 사용할 프라이빗 서브넷 목록
output "private_subnet_ids" {
  value = [for k in sort(keys(aws_subnet.app)) : aws_subnet.app[k].id]
}

# Lambda 담당자가 사용할 보안 그룹 ID 목록
output "lambda_security_group_ids" {
  value = [aws_security_group.lambda.id]
}
# lambda 리소스에 연결할 보안 그룹 ID를 출력한다.
output "lambda_security_group_id" {
  value = aws_security_group.lambda.id
}

# rds-proxy 리소스에 연결할 보안 그룹 ID를 출력한다.
output "rds_proxy_security_group_id" {
  value = aws_security_group.rds_proxy.id
}

# aurora 리소스에 연결할 보안 그룹 ID를 출력한다.
output "aurora_security_group_id" {
  value = aws_security_group.aurora.id
}

# endpoint 리소스에 연결할 보안 그룹 ID를 출력한다.
output "endpoint_security_group_id" {
  value = aws_security_group.endpoint.id
}

# Lambda 및 DB 담당자가 공유할 보안 그룹 ID를 한 번에 출력한다.
output "security_group_ids" {
  value = {
    lambda    = aws_security_group.lambda.id
    rds_proxy = aws_security_group.rds_proxy.id
    aurora    = aws_security_group.aurora.id
    endpoint  = aws_security_group.endpoint.id
  }
}

output "interface_endpoint_ids" {
  description = "AWS API private interface endpoint IDs"
  value       = { for k, v in aws_vpc_endpoint.interface : k => v.id }
}

output "vpn_connection_id" {
  value = var.enable_vpn ? aws_vpn_connection.onprem[0].id : null
}

output "vpn_gateway_id" {
  value = var.enable_vpn ? aws_vpn_gateway.main[0].id : null
}

# 터널 외부 IP만 출력한다. 사전 공유 키와 VPN 장비 설정은 일반 출력에 포함하지 않는다.
output "vpn_tunnel_public_ips" {
  value = var.enable_vpn ? [aws_vpn_connection.onprem[0].tunnel1_address, aws_vpn_connection.onprem[0].tunnel2_address] : []
}
