# AWS 측 VPN 종단점. 퍼블릭 서브넷 및 Internet Gateway 없이 VPC에 연결한다.
# 온프레미스 VPN 장비의 공인 IPv4가 확인된 뒤에만 생성한다.
resource "aws_vpn_gateway" "main" {
  count  = var.enable_vpn ? 1 : 0
  vpc_id = aws_vpc.main.id
  tags = {
    Name = "${var.project_name}-vgw"
  }
}

# 온프레미스 IPsec 장비의 공인 IP를 등록한다. 그림의 172.16.10.100은 내부 IP이다.
resource "aws_customer_gateway" "onprem" {
  count      = var.enable_vpn ? 1 : 0
  bgp_asn    = 65000
  ip_address = var.customer_gateway_public_ip
  type       = "ipsec.1"
  tags = {
    Name = "${var.project_name}-onprem-cgw"
  }
  lifecycle {
    precondition {
      condition     = can(cidrnetmask("${var.customer_gateway_public_ip}/32")) && var.customer_gateway_public_ip != ""
      error_message = "VPN을 활성화하려면 온프레미스 VPN 장비의 실제 공인 IPv4를 입력해야 합니다."
    }
  }
}

# 단일 VPC와 온프레미스 간 IPsec VPN 연결(기본 2개 터널). 정적 라우팅을 사용한다.
resource "aws_vpn_connection" "onprem" {
  count               = var.enable_vpn ? 1 : 0
  vpn_gateway_id      = aws_vpn_gateway.main[0].id
  customer_gateway_id = aws_customer_gateway.onprem[0].id
  type                = "ipsec.1"
  static_routes_only  = true
  tags = {
    Name = "${var.project_name}-onprem-vpn"
  }
}

# 복제 서버만 VPN으로 연결할 수 있도록 기본적으로 /32 경로를 사용한다.
resource "aws_vpn_connection_route" "onprem" {
  for_each               = var.enable_vpn ? var.onprem_replication_cidrs : toset([])
  destination_cidr_block = each.value
  vpn_connection_id      = aws_vpn_connection.onprem[0].id
}

# DB 서브넷에만 온프레미스 복제 네트워크 경로를 전파한다.
# VPN 터널이 UP 상태가 되어야 경로가 활성화된다.
resource "aws_vpn_gateway_route_propagation" "db" {
  for_each       = var.enable_vpn ? var.subnet_layout : {}
  vpn_gateway_id = aws_vpn_gateway.main[0].id
  route_table_id = aws_route_table.db[each.key].id
  depends_on     = [aws_vpn_connection_route.onprem]
}

# 온프레미스 MySQL replica가 Aurora Writer에 직접 연결하여 binlog를 읽는다.
# RDS Proxy는 일반 애플리케이션 쿼리용으로만 사용한다.
resource "aws_vpc_security_group_ingress_rule" "onprem_replication" {
  for_each          = var.enable_vpn ? var.onprem_replication_cidrs : toset([])
  security_group_id = aws_security_group.aurora.id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 3306
  to_port           = 3306
  description       = "On-premises MySQL replica over site-to-site VPN"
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
