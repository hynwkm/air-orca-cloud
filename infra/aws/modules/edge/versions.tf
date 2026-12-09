# Terraform CLI와 Provider 버전 규칙.
# Terraform 자체의 실행 요구사항을 선언하는 블록.
terraform {
  # 실행할 Terraform CLI 버전 범위.
  required_version = ">= 1.9.0, < 2.0.0"
  # 이 코드를 실행하는 데 필요한 Provider를 선언한다.
  required_providers {
    # 해당 Provider의 공급처와 필요 조건을 정의한다.
    aws = {
      # Terraform Registry에서 내려받을 Provider의 공급처와 이름.
      source = "hashicorp/aws"
      # Provider의 허용 버전 범위.
      version               = "~> 6.0"
      configuration_aliases = [aws.virginia]
    }
    # 해당 Provider의 공급처와 필요 조건을 정의한다.
    random = {
      # Terraform Registry에서 내려받을 Provider의 공급처와 이름.
      source = "hashicorp/random"
      # Provider의 허용 버전 범위.
      version = "~> 3.7"
    }
  }
}
