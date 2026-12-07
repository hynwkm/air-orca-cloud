# 루트 입력 변수: 타입, 기본값 및 검증 조건을 정의한다.
# AWS 서비스의 기본 리전(서울).
variable "aws_region" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
  # 입력하지 않았을 때 사용할 기본값.
  default = "ap-northeast-2"
}

# 리소스 이름 앞에 붙일 프로젝트 이름.
variable "project_name" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
  # 입력하지 않았을 때 사용할 기본값.
  default = "airline-edge"
  # 입력값이 올바른지 검사한다. 조건이 거짓이면 오류를 출력한다.
  validation {
    # 프로젝트명은 소문자로 시작하고 영문 소문자·숫자·하이픈만 허용한다.
    condition = can(regex("^[a-z][a-z0-9-]{1,24}[a-z0-9]$", var.project_name))
    # 입력값 검증에 실패했을 때 보여줄 안내 문구.
    error_message = "프로젝트명은 소문자 영문으로 시작하는 3~26자 영문/숫자/하이픈으로 입력하세요."
  }
}

# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
variable "domain_name" {
  # 이 설정이나 리소스에 대한 설명.
  description = "보유한 웹 도메인(예: airline.example.com). 미사용 시 빈 문자열."
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
  # 입력하지 않았을 때 사용할 기본값.
  default = ""
  # 입력값이 올바른지 검사한다. 조건이 거짓이면 오류를 출력한다.
  validation {
    # 도메인과 호스팅 영역 ID가 둘 다 있거나 둘 다 비어 있어야 한다.
    condition = (var.domain_name == "") == (var.hosted_zone_id == "")
    # 입력값 검증에 실패했을 때 보여줄 안내 문구.
    error_message = "domain_name과 hosted_zone_id는 함께 입력하거나 둘 다 비워야 합니다."
  }
  # 입력값이 올바른지 검사한다. 조건이 거짓이면 오류를 출력한다.
  validation {
    # 정규식 또는 비교식을 이용해 입력 형식이 올바른지 검사한다.
    condition = var.domain_name == "" || can(regex("^[a-z0-9][a-z0-9.-]+[a-z0-9]$", var.domain_name))
    # 입력값 검증에 실패했을 때 보여줄 안내 문구.
    error_message = "도메인은 HTTPS나 슬래시 없이 소문자 호스트명으로 입력하세요."
  }
}

# 기존 Route 53 퍼블릭 호스팅 영역의 ID.
variable "hosted_zone_id" {
  # 이 설정이나 리소스에 대한 설명.
  description = "기존 Route 53 퍼블릭 호스팅 영역 ID. 새 영역을 자동 생성하지 않습니다."
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
  # 입력하지 않았을 때 사용할 기본값.
  default = ""
}

# 팀원이 만든 API Gateway 호스트명(https://와 경로 제외).
variable "api_origin_domain" {
  # 이 설정이나 리소스에 대한 설명.
  description = "2단계 HTTP API 호스트명. 예: abc.execute-api.ap-northeast-2.amazonaws.com"
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
  # 입력하지 않았을 때 사용할 기본값.
  default = ""
  # 입력값이 올바른지 검사한다. 조건이 거짓이면 오류를 출력한다.
  validation {
    # 정규식 또는 비교식을 이용해 입력 형식이 올바른지 검사한다.
    condition = var.api_origin_domain == "" || can(regex("^[a-z0-9.-]+$", var.api_origin_domain))
    # 입력값 검증에 실패했을 때 보여줄 안내 문구.
    error_message = "API 원본에는 HTTPS 또는 경로 없이 호스트명만 넣으세요."
  }
}

# API stage 경로. 예: /prod. 기본 stage라면 빈 문자열.
variable "api_origin_path" {
  # 이 설정이나 리소스에 대한 설명.
  description = "API stage 경로. $default이면 빈 문자열, 예: /prod"
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
  # 입력하지 않았을 때 사용할 기본값.
  default = ""
  # 입력값이 올바른지 검사한다. 조건이 거짓이면 오류를 출력한다.
  validation {
    # 정규식 또는 비교식을 이용해 입력 형식이 올바른지 검사한다.
    condition = var.api_origin_path == "" || can(regex("^/[^/]+$", var.api_origin_path))
    # 입력값 검증에 실패했을 때 보여줄 안내 문구.
    error_message = "API 원본 경로는 빈 문자열 또는 /prod 같은 단일 stage 경로입니다."
  }
}

# 팀장이 만든 CloudFront용 WAF Web ACL의 ARN.
variable "waf_web_acl_arn" {
  # 이 설정이나 리소스에 대한 설명.
  description = "팀장의 CloudFront GLOBAL WAFv2 Web ACL ARN. 미연동 시 빈 문자열."
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = string
  # 입력하지 않았을 때 사용할 기본값.
  default = ""
}

# S3 삭제 시 내부 파일과 버전까지 삭제할지 결정하는 안전 옵션.
variable "force_destroy_bucket" {
  # 이 설정이나 리소스에 대한 설명.
  description = "true이면 destroy 때 이 프로젝트의 S3 객체와 버전도 삭제합니다."
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = bool
  # 입력하지 않았을 때 사용할 기본값.
  default = false
}

# AWS 리소스에 붙이는 공통 관리용 이름표.
variable "tags" {
  # 입력 데이터의 종류를 정한다(string=문자, bool=참/거짓, list=목록).
  type = map(string)
  # 입력하지 않았을 때 사용할 기본값.
  default = {
    # 프로젝트를 구분하는 태그.
    Project = "airline-reservation"
    # 프로젝트 내 담당 영역을 나타내는 태그.
    Component = "edge"
    # 어떤 도구가 리소스를 관리하는지 표시하는 태그.
    ManagedBy = "Terraform"
  }
}
