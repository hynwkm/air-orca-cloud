# ==========================================
# Cognito Pre Sign-up Lambda IAM Role
# ==========================================

# Lambda 실행 역할 생성
resource "aws_iam_role" "pre_sign_up" {
  name = "${var.project_name}-pre-sign-up-lambda-role"

  # Lambda 서비스가 해당 IAM Role을 사용할 수 있도록 허용
  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"

        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

# CloudWatch Logs 기록 권한 부여
resource "aws_iam_role_policy_attachment" "pre_sign_up_logs" {
  role       = aws_iam_role.pre_sign_up.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

# Cognito 회원가입 자동 승인 Lambda
resource "aws_lambda_function" "pre_sign_up" {
  #checkov:skip=CKV_AWS_50:X-Ray 추적 기능은 현재 프로젝트에서 사용하지 않습니다.
  #checkov:skip=CKV_AWS_115:초기 서비스의 가입 트래픽을 고려할 때 별도 동시 실행 용량을 예약할 필요가 없습니다.
  #checkov:skip=CKV_AWS_117:Cognito 가입 트리거는 VPC 내부 리소스에 접근하지 않습니다.
  #checkov:skip=CKV_AWS_116:Cognito가 동기식으로 호출하므로 Lambda DLQ를 적용할 수 없습니다.
  #checkov:skip=CKV_AWS_272:현재 아티팩트 서명 배포 체계를 운영하지 않으므로 추후 도입 시 검토합니다.
  function_name = "${var.project_name}-pre-sign-up"
  role          = aws_iam_role.pre_sign_up.arn
  handler       = "com.airorca.PreSignUpHandler::handleRequest"
  runtime       = var.runtime
  timeout       = 5
  memory_size   = 512

  filename         = var.pre_sign_up_package
  source_code_hash = filebase64sha256(var.pre_sign_up_package)

  depends_on = [
    aws_iam_role_policy_attachment.pre_sign_up_logs
  ]
}

