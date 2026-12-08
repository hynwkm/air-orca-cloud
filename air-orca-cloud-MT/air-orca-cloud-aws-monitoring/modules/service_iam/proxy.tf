# ==============================================================================
# [서비스 IAM 모듈 - RDS Proxy 역할] DB 자격 증명(Secrets Manager) 조회 전용 역할
# - 인증 구조: Lambda는 IAM 토큰으로 Proxy에 접속하고, Proxy는 이 역할을 통해 Secret을 읽어 Aurora에 접속한다.
# - Lambda가 DB 비밀번호(Secret)에 직접 접근할 수 없도록 권한을 Proxy 역할에만 격리한다.
# ==============================================================================

resource "aws_iam_role" "proxy" {
  name = "${var.name_prefix}-rds-proxy"
  # RDS 서비스가 이 역할을 수임해 Proxy의 DB 인증에 사용하도록 허용한다.
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "rds.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy" "proxy" {
  name = "db-credentials"
  role = aws_iam_role.proxy.name

  # Secret과 고객 관리형 KMS 키가 잘못된 리전(예: us-east-1)에서 지정되는 실수를 plan 단계에서 차단한다.
  lifecycle {
    precondition {
      condition     = alltrue([for arn in values(var.secret_arns) : split(":", arn)[3] == local.region])
      error_message = "secret_arns는 booking_queue_arn과 같은 AWS 리전에 있어야 합니다."
    }
    precondition {
      condition     = alltrue([for k in var.secret_kms_key_arns : split(":", k)[3] == local.region])
      error_message = "secret_kms_key_arns는 booking_queue_arn과 같은 AWS 리전에 있어야 합니다."
    }
  }

  policy = jsonencode({
    Version = "2012-10-17"
    # 조회·워커 계정의 Secret 읽기만 허용하며, sort()로 배열 순서를 고정해 멱등성을 보장한다.
    # 고객 관리형 KMS 키가 지정된 경우에만 Secrets Manager 경유 복호화(kms:ViaService)를 추가 허용한다.
    Statement = concat([{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = sort(values(var.secret_arns))
      }], length(var.secret_kms_key_arns) == 0 ? [] : [{
      Effect    = "Allow"
      Action    = "kms:Decrypt"
      Resource  = sort(distinct(var.secret_kms_key_arns))
      Condition = { StringEquals = { "kms:ViaService" = "secretsmanager.${local.region}.amazonaws.com" } }
    }])
  })
}
