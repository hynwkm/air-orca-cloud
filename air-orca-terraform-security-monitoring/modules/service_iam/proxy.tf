# Proxy만 두 DB 계정의 Secret을 읽는다. Lambda는 IAM 토큰으로 Proxy에 접속한다.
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
  policy = jsonencode({
    Version = "2012-10-17"
    # Proxy가 조회·워커 계정의 Secret을 읽도록 허용한다.
    # 고객 관리형 키를 지정한 경우에만 Secrets Manager를 통한 복호화를 허용한다.
    Statement = concat([{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = values(var.secret_arns)
      }], length(var.secret_kms_key_arns) == 0 ? [] : [{
      Effect    = "Allow"
      Action    = "kms:Decrypt"
      Resource  = var.secret_kms_key_arns
      Condition = { StringEquals = { "kms:ViaService" = "secretsmanager.${local.region}.amazonaws.com" } }
    }])
  })
}
