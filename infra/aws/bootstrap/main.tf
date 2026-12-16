data "aws_caller_identity" "current" {}

variable "state_bucket_name" {
  description = "S3 bucket name for Terraform state (leave empty for air-orca-terraform-state-<account_id>)"
  type        = string
  default     = ""
}

locals {
  state_bucket_name = var.state_bucket_name != "" ? var.state_bucket_name : "air-orca-terraform-state-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket" "terraform_state" {
  #checkov:skip=CKV2_AWS_62: Terraform 상태 버킷에는 S3 이벤트 알림이 필요하지 않음
  #checkov:skip=CKV_AWS_144: 단일 리전(ap-northeast-2) Terraform 상태 버킷으로 교차 리전 복제 제외
  #checkov:skip=CKV2_AWS_61: Terraform 상태 이력 보존을 위해 수명 주기 만료 규칙을 적용하지 않음
  #checkov:skip=CKV_AWS_18: 부트스트랩 상태 버킷 자체의 S3 액세스 로깅은 제외
  #checkov:skip=CKV_AWS_145: 기본 SSE-S3(AES256) 암호화를 사용하므로 KMS 키 별도 지정 제외
  bucket = local.state_bucket_name
}

output "state_bucket_name" {
  value = aws_s3_bucket.terraform_state.bucket
}

resource "aws_s3_bucket_versioning" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "terraform_state" {
  bucket = aws_s3_bucket.terraform_state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "terraform_state" {
  bucket                  = aws_s3_bucket.terraform_state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
