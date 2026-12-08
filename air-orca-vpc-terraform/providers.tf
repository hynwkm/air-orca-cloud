# AWS CLI에 설정된 자격 증명을 사용하여 지정 리전에 리소스를 생성한다.
provider "aws" {
  region = var.aws_region
  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "Terraform"
      Component = "Network"
    }
  }
}
