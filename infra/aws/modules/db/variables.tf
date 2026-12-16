# Root 설정: Aurora 관리자 암호
variable "db_password" {
  description = "Aurora administrator password"
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "db_subnet_group_name" {
  description = "DB subnet group managed by the VPC module"
  type        = string
}

# VPC 모듈 출력: Aurora가 사용할 프라이빗 DB 서브넷 ID
variable "private_db_subnet_ids" {
  description = "Private DB subnet IDs in two different Availability Zones"
  type        = list(string)

  validation {
    condition     = length(var.private_db_subnet_ids) == 2 && length(distinct(var.private_db_subnet_ids)) == 2
    error_message = "Exactly two distinct DB subnet IDs must be provided."
  }
}

# VPC 모듈 출력: DB 서브넷에 대응하는 가용 영역
variable "db_availability_zones" {
  description = "Availability Zones corresponding to the DB subnet IDs in the same order"
  type        = list(string)

  validation {
    condition     = length(var.db_availability_zones) == 2 && length(distinct(var.db_availability_zones)) == 2
    error_message = "Exactly two distinct Availability Zones must be provided."
  }
}

# VPC 모듈 출력: Aurora 전용 보안 그룹 ID
variable "aurora_security_group_id" {
  description = "Security group ID for Aurora"
  type        = string
}

# VPC 모듈 출력: RDS Proxy 전용 보안 그룹 ID
variable "rds_proxy_security_group_id" {
  description = "Security group ID for RDS Proxy"
  type        = string
}

variable "vpc_id" {
  description = "VPC for the isolated database initializer"
  type        = string
}

variable "endpoint_security_group_id" {
  description = "Existing Secrets Manager VPC endpoint security group"
  type        = string
}

variable "db_init_source_dir" {
  description = "Directory prepared automatically by Terraform during apply"
  type        = string
}

variable "db_init_build_interpreter" {
  description = "Interpreter executable and arguments for the local DB package build"
  type        = list(string)
  default     = null
}

variable "skip_final_snapshot" {
  description = "Skip final Aurora snapshot on destroy (recommended true for dev/lab)"
  type        = bool
  default     = true
}

variable "replication_host" {
  description = "Exact IPv4 source address Aurora sees for the on-premises replica"
  type        = string
  validation {
    condition     = can(cidrnetmask("${var.replication_host}/32"))
    error_message = "replication_host must be one IPv4 address, without a CIDR suffix or wildcard."
  }
}

