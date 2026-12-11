# 정적 웹 파일 저장소: CloudFront의 S3 REST 원본으로 사용한다.
resource "aws_s3_bucket" "frontend" {
  #checkov:skip=CKV_AWS_144: 리전 간 복제는 프로젝트 범위에서 제외
  #checkov:skip=CKV2_AWS_61: 수명 주기 정책은 프로젝트 범위에서 제외
  #checkov:skip=CKV2_AWS_62: 정적 웹 버킷의 이벤트 알림 미사용
  #checkov:skip=CKV_AWS_145: KMS 암호화는 프로젝트 범위에서 제외
  #checkov:skip=CKV_AWS_18: S3 접근 로그는 프로젝트 범위에서 제외

  bucket        = "${var.bucket_name_prefix}-frontend"
  force_destroy = var.force_destroy
}

# 객체 소유권을 버킷 소유자로 통일하고 ACL을 비활성화한다.
resource "aws_s3_bucket_ownership_controls" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# S3 버킷의 모든 퍼블릭 접근을 차단한다.
resource "aws_s3_bucket_public_access_block" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# 객체를 덮어쓰거나 삭제할 때 이전 버전을 보관한다.
resource "aws_s3_bucket_versioning" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  versioning_configuration {
    status = "Enabled"
  }
}

# 저장 객체의 기본 암호화 방식으로 SSE-S3를 사용한다.
resource "aws_s3_bucket_server_side_encryption_configuration" "frontend" {
  bucket = aws_s3_bucket.frontend.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}
