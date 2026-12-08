# AWS 접속 설정: 기본 리전과 CloudFront 인증서 전용 리전 설정.
# 서울: S3, Cognito 등. 인증 정보는 AWS CLI/환경 변수에서 가져옵니다.
# AWS 리소스에 접근하는 Provider 설정. 인증 정보는 코드에 저장하지 않는다.
provider "aws" {
  # AWS API를 호출할 리전.
  region = var.aws_region
  # Provider가 지원하는 리소스에 공통 태그를 붙인다.
  default_tags {
    # AWS 리소스에 붙이는 공통 관리용 이름표.
    tags = var.tags
  }
}

# CloudFront 사용자 지정 인증서는 반드시 us-east-1.
# AWS 리소스에 접근하는 Provider 설정. 인증 정보는 코드에 저장하지 않는다.
provider "aws" {
  # 기본 Provider와 구분할 별칭 이름. ACM 호출에 사용한다.
  alias = "virginia"
  # AWS API를 호출할 리전.
  region = "us-east-1"
  # Provider가 지원하는 리소스에 공통 태그를 붙인다.
  default_tags {
    # AWS 리소스에 붙이는 공통 관리용 이름표.
    tags = var.tags
  }
}
