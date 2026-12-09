# 서울 리전
provider "aws" {
  region = var.aws_region
}

# CloudFront용 ACM 및 WAF 리전
provider "aws" {
  alias  = "use1"
  region = "us-east-1"
}

# VPC 기존 태그 설정 유지
provider "aws" {
  alias  = "network"
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "Terraform"
      Component = "Network"
    }
  }
}