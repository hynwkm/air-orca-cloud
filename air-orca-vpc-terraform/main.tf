# Lambda, RDS Proxy, Aurora 등에서 사용할 격리된 네트워크를 생성한다.
resource "aws_vpc" "main" {
  #checkov:skip=CKV2_AWS_11: VPC flow logging intentionally disabled
  #trivy:ignore:AWS-0178
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = {
    Name = "${var.project_name}-vpc"
  }
}
