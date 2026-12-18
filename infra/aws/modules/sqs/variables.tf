# Root 설정: 프로젝트 이름
variable "project_name" {
  type = string
}

# Root 설정: lambda timeout (초 단위)
variable "lambda_timeout_seconds" {
  description = "Lambda function timeout in seconds"
  type        = number

}
