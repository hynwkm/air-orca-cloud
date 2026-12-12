# General configuration
variable "environment" {
  description = "Deployment environment"
  type        = string
}

variable "runtime" {
  description = "Runtime of the Lambda function"
  type        = string
}

# Lambda functions
variable "functions" {
  description = "Configuration for lambda functions"
  type = map(object({
    handler                        = string
    deployment_package             = string
    reserved_concurrent_executions = optional(number, -1)
    timeout                        = optional(number, 10)
  }))
}

variable "common_layer_package" {
  description = "Path to the ZIP package containing shared Lambda dependencies"
  type        = string
}

# Networking
variable "private_subnet_ids" {
  description = "Private subnet IDs for Lambda network access"
  type        = list(string)
}

variable "lambda_security_group_ids" {
  description = "Security group IDs assigned to Lambda"
  type        = list(string)
}

# Database
variable "db_connections" {
  description = "DB를 사용하는 Lambda별 Proxy 주소와 Secret ARN"

  type = map(object({
    host       = string
    database   = string
    secret_arn = string
  }))
}

# Messaging
variable "reservation_queue_arn" {
  description = "Reservation SQS ARN"
  type        = string
}
