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
