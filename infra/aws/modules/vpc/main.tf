# Lambda, RDS Proxy, Aurora 등에서 사용할 격리된 네트워크를 생성한다.
#trivy:ignore:AWS-0178
resource "aws_vpc" "main" {
  #checkov:skip=CKV2_AWS_11: VPC flow logging intentionally disabled
  #checkov:skip=CKV2_AWS_12: 기본 보안 그룹의 인바운드 및 아웃바운드 트래픽을 모두 차단하도록 명시함
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = {
    Name = "${var.project_name}-vpc"
  }
}
