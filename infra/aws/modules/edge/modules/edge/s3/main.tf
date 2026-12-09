# 웹페이지 보관 창고 / 실제 리소스와 설정
# 정적 웹 파일 저장소: 공개 웹사이트 호스팅이 아닌 S3 REST 원본 사용.
# 웹페이지 파일을 담을 S3 버킷을 만든다.
resource "aws_s3_bucket" "frontend" {
  #checkov:skip=CKV_AWS_144: 리전 간 복제는 프로젝트 범위에서 제외
  #checkov:skip=CKV2_AWS_61: 수명 주기 정책은 프로젝트 범위에서 제외
  #checkov:skip=CKV2_AWS_62: 정적 웹 버킷의 이벤트 알림 미사용
  #checkov:skip=CKV_AWS_145: KMS 암호화는 프로젝트 범위에서 제외
  #checkov:skip=CKV_AWS_18: S3 접근 로그는 프로젝트 범위에서 제외
  # 설정을 적용하거나 파일을 올릴 S3 버킷 이름/ID.
  bucket = var.bucket_name
  # 버킷 삭제 시 남은 객체까지 강제로 삭제할지 결정.
  force_destroy = var.force_destroy
}

# 객체 소유권을 버킷 소유자에게 통일하고 ACL을 비활성화한다.
resource "aws_s3_bucket_ownership_controls" "frontend" {
  # 설정을 적용하거나 파일을 올릴 S3 버킷 이름/ID.
  bucket = aws_s3_bucket.frontend.id
  # 해당 리소스의 세부 규칙.
  rule {
    # 버킷 소유자가 객체를 소유하며 ACL은 비활성화한다.
    object_ownership = "BucketOwnerEnforced"
  }
}

# S3의 공개 접근 설정 네 가지를 차단한다.
resource "aws_s3_bucket_public_access_block" "frontend" {
  # 설정을 적용하거나 파일을 올릴 S3 버킷 이름/ID.
  bucket = aws_s3_bucket.frontend.id
  # 새 공개 ACL 설정을 차단한다.
  block_public_acls = true
  # 새 공개 버킷 정책을 차단한다.
  block_public_policy = true
  # 기존 공개 ACL 권한을 무시한다.
  ignore_public_acls = true
  # 공개 버킷 정책을 통한 접근을 제한한다.
  restrict_public_buckets = true
}

# 파일을 덮어쓸 때 이전 버전을 보관하도록 설정한다.
resource "aws_s3_bucket_versioning" "frontend" {
  # 설정을 적용하거나 파일을 올릴 S3 버킷 이름/ID.
  bucket = aws_s3_bucket.frontend.id
  # 버전 관리 활성화 여부.
  versioning_configuration {
    # 버전 관리 상태를 Enabled로 설정한다.
    status = "Enabled"
  }
}

# 저장하는 파일을 서버 측에서 암호화한다.
resource "aws_s3_bucket_server_side_encryption_configuration" "frontend" {
  # 설정을 적용하거나 파일을 올릴 S3 버킷 이름/ID.
  bucket = aws_s3_bucket.frontend.id
  # 해당 리소스의 세부 규칙.
  rule {
    # 새 객체에 적용할 기본 암호화 방식.
    apply_server_side_encryption_by_default {
      # SSE-S3 방식(AES256)으로 저장 데이터를 암호화한다.
      sse_algorithm = "AES256"
    }
  }
}
