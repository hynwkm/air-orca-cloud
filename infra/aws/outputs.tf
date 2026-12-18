# Application access
output "website_url" {
  value = var.domain_name != "" ? "https://${var.domain_name}/" : "https://${module.cloudfront.domain_name}/"
}

output "cloudfront_url" {
  value = "https://${module.cloudfront.domain_name}/"
}

# Deployment management
output "cloudfront_distribution_id" {
  value = module.cloudfront.id
}

output "bucket_name" {
  value = module.s3.bucket_name
}

# Database
output "aurora_writer_endpoint" {
  value = module.db.writer_endpoint
}

# Hybrid connectivity
output "vpc_cidr" {
  value = module.vpc.vpc_cidr
}

output "vpn_connection_id" {
  value = module.vpc.vpn_connection_id
}

output "vpn_tunnel_public_ips" {
  value = module.vpc.vpn_tunnel_public_ips
}
