
variable "private_db_subnet_ids" {
  description = "Aurora와 RDS Proxy가 사용할 서로 다른 두 AZ의 DB 서브넷 ID"
  type        = list(string)

  validation {
    condition     = length(var.private_db_subnet_ids) == 2 && length(distinct(var.private_db_subnet_ids)) == 2
    error_message = "서로 다른 DB 서브넷 ID 두 개를 전달"
  }
}

variable "db_availability_zones" {
  description = "DB 서브넷 ID와 동일한 순서의 AZ 목록"
  type        = list(string)

  validation {
    condition     = length(var.db_availability_zones) == 2 && length(distinct(var.db_availability_zones)) == 2
    error_message = "DB 서브넷에 대응하는 서로 다른 AZ 두 개를 전달"
  }
}

variable "aurora_security_group_id" {
  description = "공통 VPC 모듈에서 생성한 Aurora 전용 보안 그룹 ID"
  type        = string
}

variable "rds_proxy_security_group_id" {
  description = "공통 VPC 모듈에서 생성한 RDS Proxy 전용 보안 그룹 ID"
  type        = string
}
