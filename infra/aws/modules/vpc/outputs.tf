# Lambda 모듈: Lambda VPC 설정에 사용
output "vpc_id" {
  value = aws_vpc.main.id
}

output "endpoint_security_group_id" {
  value = aws_security_group.endpoint.id
}

output "private_subnet_ids" {
  value = [for k in sort(keys(aws_subnet.app)) : aws_subnet.app[k].id]
}

output "lambda_security_group_ids" {
  value = [aws_security_group.lambda.id]
}

# RDS Proxy 모듈: Proxy 보안 그룹 설정에 사용
output "rds_proxy_security_group_id" {
  value = aws_security_group.rds_proxy.id
}

# Aurora 모듈: 클러스터 보안 그룹 설정에 사용
output "aurora_security_group_id" {
  value = aws_security_group.aurora.id
}

# Aurora 모듈: DB 서브넷 그룹 설정에 사용
output "private_db_subnet_ids" {
  value = [for k in sort(keys(aws_subnet.db)) : aws_subnet.db[k].id]
}

# Aurora 모듈: DB 서브넷에 대응하는 가용 영역
output "db_availability_zones" {
  value = [for k in sort(keys(aws_subnet.db)) : aws_subnet.db[k].availability_zone]
}

output "db_subnet_group_name" {
  value = aws_db_subnet_group.main.name
}

# Root 출력: 온프레미스 VPN 라우터의 AWS 네트워크 경로 설정에 사용
output "vpc_cidr" {
  value = aws_vpc.main.cidr_block
}

# Root 출력: 온프레미스 VPN 라우터의 터널 설정에 사용
output "vpn_tunnel_public_ips" {
  value = var.enable_vpn ? [
    aws_vpn_connection.onprem[0].tunnel1_address,
    aws_vpn_connection.onprem[0].tunnel2_address
  ] : []
}

output "vpn_connection_id" {
  value = var.enable_vpn ? aws_vpn_connection.onprem[0].id : null
}
