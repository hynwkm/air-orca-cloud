# Root 설정: 프로젝트 이름
variable "project_name" {
  description = "Project name"
  type        = string
}

# Root 설정: 배포 환경
variable "environment" {
  description = "Deployment environment"
  type        = string
}

# Root 설정: Lambda 실행 환경
variable "runtime" {
  description = "Runtime of the Lambda function"
  type        = string
}

# Root 설정: Lambda 함수별 배포 및 실행 구성
variable "functions" {
  description = "Configuration for lambda functions"
  type = map(object({
    handler                        = string
    deployment_package             = string
    reserved_concurrent_executions = optional(number, -1)
    timeout                        = optional(number, 10)
  }))
}

# Root 설정: 공통 Layer 배포 패키지 경로
variable "common_layer_package" {
  description = "Path to the ZIP package containing shared Lambda dependencies"
  type        = string
}

# VPC 모듈 출력: Lambda 네트워크 연결 설정
variable "private_subnet_ids" {
  description = "Private subnet IDs for Lambda network access"
  type        = list(string)
}

variable "lambda_security_group_ids" {
  description = "Security group IDs assigned to Lambda"
  type        = list(string)
}

# ElastiCache 모듈 출력: 캐시 접근 및 인증 설정 
# variable "elasticache_cache_arn" {
#   description = "ElastiCache ARN"
#   type        = string
# }

# variable "elasticache_user_arn" {
#   description = "Elasticache user ARN"
#   type        = string
# }

# Database
variable "db_connections" {
  description = "DB를 사용하는 Lambda별 Proxy 주소와 Secret ARN"

  type = map(object({
    host       = string
    database   = string
    secret_arn = string
  }))
}

# RDS Proxy 모듈 출력: DB 사용자 IAM 인증 설정
variable "reservation_queue_arn" {
  description = "Reservation SQS ARN"
  type        = string
}


# VPC와 공용 Layer를 사용하지 않는 별도 리소스로 구성할 예정
# Cognito Pre Sign-up Lambda 배포 패키지 경로
variable "pre_sign_up_package" {
  description = "Path to the Cognito Pre Sign-up Lambda JAR file"
  type        = string
}
