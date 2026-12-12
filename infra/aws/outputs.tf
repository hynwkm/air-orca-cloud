# VPC ID
output "vpc_id" {
  value = module.vpc.vpc_id
}

# Lambda용 프라이빗 서브넷
output "private_app_subnet_ids" {
  value = module.vpc.private_app_subnet_ids
}

# Aurora용 프라이빗 서브넷
output "private_db_subnet_ids" {
  value = module.vpc.private_db_subnet_ids
}

# Lambda 보안 그룹
output "lambda_security_group_id" {
  value = module.vpc.lambda_security_group_id
}

# WAF ARN
output "web_acl_arn" {
  value = module.waf.web_acl_arn
}

# site-to-site VPN
output "vpn_connection_id" {
  value = module.vpc.vpn_connection_id
}

output "vpn_tunnel_public_ips" {
  value = module.vpc.vpn_tunnel_public_ips
}

output "aurora_writer_endpoint" {
  value = module.db.writer_endpoint
}
