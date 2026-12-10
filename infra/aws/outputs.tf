# 온프레미스 VPN 라우터의 AWS 네트워크 경로 설정에 사용
output "vpc_cidr" {
  value = module.vpc.vpc_cidr
}

# 온프레미스 VPN 라우터의 터널 설정에 사용
output "vpn_tunnel_public_ips" {
  value = module.vpc.vpn_tunnel_public_ips
}
