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

# Database and cache access
variable "elasticache_cache_arn" {
  description = "ElastiCache ARN"
  type        = string
}

variable "elasticache_user_arn" {
  description = "Elasticache user ARN"
  type        = string
}

variable "rds_proxy_db_user_arn" {
  description = "RDS Proxy db user ARN for IAM auth"
  type        = string
}

# Messaging
variable "reservation_queue_arn" {
  description = "Reservation SQS ARN"
  type        = string
}
