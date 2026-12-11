# 상단 엣지 전체 조립 / 필요한 Provider 선언
# Terraform 자체의 실행 요구사항을 선언하는 블록.
terraform {
  # 이 코드를 실행하는 데 필요한 Provider를 선언한다.
  required_providers {
    # 해당 Provider의 공급처와 필요 조건을 정의한다.
    aws = {
      # Terraform Registry에서 내려받을 Provider의 공급처와 이름.
      source = "hashicorp/aws"
      # 부모에게서 별칭 AWS Provider도 전달받을 수 있도록 선언한다.
      configuration_aliases = [aws.virginia]
    }
    # 해당 Provider의 공급처와 필요 조건을 정의한다.
    random = {
      # Terraform Registry에서 내려받을 Provider의 공급처와 이름.
      source = "hashicorp/random"
    }
  }
}
