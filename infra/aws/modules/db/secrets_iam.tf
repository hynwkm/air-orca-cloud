# Secrets Manager → 보안 암호 이름 설정
resource "aws_secretsmanager_secret" "app" {

  #checkov:skip=CKV_AWS_149:Using AWS managed Secrets Manager encryption key
  #checkov:skip=CKV2_AWS_57:Automatic rotation excluded from temporary lab scope

  for_each    = toset(["orca_read", "orca_write", "orca_repl", "orca_staff"])
  name_prefix = "air-orca/${each.key}-"
}

# air-orca/orca_read-XXXX 보안 암호 생성
# air-orca/orca_write-XXXX 보안 암호 생성
# air-orca/orca_repl-XXXX 보안 암호 생성
# air-orca/orca_staff-XXXX 보안 암호 생성


# 각 DB 계정의 비밀번호 임시 생성 / 영문 + 숫자 32자, 특수문자 제외
ephemeral "random_password" "app" {
  for_each    = aws_secretsmanager_secret.app
  length      = 32
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

# Secrets Manager → 새 보안 암호 저장 → Amazon RDS 데이터베이스 자격 증명
resource "aws_secretsmanager_secret_version" "app" {
  for_each  = aws_secretsmanager_secret.app # 계정 이름
  secret_id = each.value.id                 # 계정의 보안 암호 ID

  secret_string_wo = jsonencode({
    # Aurora DB 선택
    engine              = "mysql"
    host                = aws_rds_cluster.db.endpoint           # Aurora DB endpoint 주소
    port                = aws_rds_cluster.db.port               # Aurora DB port
    dbname              = aws_rds_cluster.db.database_name      # airline
    dbClusterIdentifier = aws_rds_cluster.db.cluster_identifier # air-orca-cluster

    username = each.key
    password = ephemeral.random_password.app[each.key].result
  })

  # 쓰기 전용 값의 갱신 번호 / 버전 번호를 사용해 변경 감지
  secret_string_wo_version = 1
}

# Bootstrap only: the administrator is never registered with RDS Proxy.
resource "aws_secretsmanager_secret" "admin" {
  #checkov:skip=CKV_AWS_149:Using AWS managed Secrets Manager encryption key, matching application secrets
  #checkov:skip=CKV2_AWS_57:Automatic rotation excluded from temporary lab scope; bootstrap password managed by Terraform
  name_prefix = "air-orca/bootstrap-admin-"
}

resource "aws_secretsmanager_secret_version" "admin" {
  secret_id = aws_secretsmanager_secret.admin.id
  secret_string_wo = jsonencode({
    username = aws_rds_cluster.db.master_username
    password = var.db_password
  })
  secret_string_wo_version = 1
}

# RDS Proxy에 접근 가능한 계정은 3개
locals {
  proxy_secrets = {
    for name, secret in aws_secretsmanager_secret.app : name => secret
    if name != "orca_repl"
  }
}



# IAM → 역할 → 신뢰 관계 설정
# 누가 이 역할을 사용할 수 있을까? RDS 서비스
resource "aws_iam_role" "proxy" {
  name = "air-orca-rds-proxy-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "rds.amazonaws.com" } # RDS 서비스 선택
      Action    = "sts:AssumeRole"                  # 역할 사용 허용
    }]
  })
}

# IAM → 역할 → 권한 추가 → 인라인 정책 생성
# 왜 인라인 정책일까? 역할에 최소 권한만 부여하기 위해서
# 무엇을 할 수 있을까? Secrets manager의 orca_read, orca_write 조회
resource "aws_iam_role_policy" "read_secrets" {
  name = "read-air-orca-secrets"
  role = aws_iam_role.proxy.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = [for secret in local.proxy_secrets : secret.arn]
    }]
  })
}
