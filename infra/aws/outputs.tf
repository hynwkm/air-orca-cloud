output "vpc_cidr" {
  value = module.vpc.vpc_cidr
}

output "vpn_connection_id" {
  value = module.vpc.vpn_connection_id
}

output "vpn_tunnel_public_ips" {
  value = module.vpc.vpn_tunnel_public_ips
}

output "aurora_writer_endpoint" {
  value = module.db.writer_endpoint
}
