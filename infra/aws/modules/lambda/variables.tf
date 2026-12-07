variable "runtime" {
  description = "Runtime of the Lambda function"
  type        = string
}

variable "handler" {
  description = "Handler file name of the Lambda function"
  type        = string
}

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

variable "reservation_queue_arn" {
  description = "Reservation SQS ARN"
  type        = string
}

variable "reserved_concurrent_executions" {
  description = "Reserved concurrent executions for lambda function"
  type        = number
  default     = 5
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for Lambda network access"
  type        = list(string)
}

variable "lambda_security_group_ids" {
  description = "Security group IDs assigned to Lambda"
  type        = list(string)
}
