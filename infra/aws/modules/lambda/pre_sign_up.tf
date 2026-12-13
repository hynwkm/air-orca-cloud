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

# Cognito Pre Sign-up Lambda ARN
output "pre_sign_up_lambda_arn" {
  value = aws_lambda_function.pre_sign_up.arn
}

# VPC와 공용 Layer를 사용하지 않는 별도 리소스로 구성할 예정
# Cognito Pre Sign-up Lambda 배포 패키지 경로
variable "pre_sign_up_package" {
  description = "Path to the Cognito Pre Sign-up Lambda JAR file"
  type        = string
}
