# cloudwatch log group

# cloudwatch logs policy

# attach logging policy

# package the lambda function code

data "archive_file" "search_flights_package" {
  type        = "zip"
  source_file = "index.js"
  output_path = "index.zip"
}

# lambda function

#trivy:ignore:AWS-0066
resource "aws_lambda_function" "search_flights_lambda" {
  #checkov:skip=CKV_AWS_50: Lambda X-Ray 추적은 초기 구현 범위에서 제외
  #checkov:skip=CKV_AWS_116: API Gateway 동기 호출 Lambda로 DLQ 적용 대상이 아님
  #checkov:skip=CKV_AWS_272: Lambda 코드 서명은 추후 CI/CD 보안 강화 시 도입 예정

  filename                       = "index.zip"
  function_name                  = "search_flights_func"
  role                           = aws_iam_role.search_flights_lambda_role.arn
  handler                        = var.handler
  runtime                        = var.runtime
  source_code_hash               = data.archive_file.search_flights_package.output_base64sha256
  reserved_concurrent_executions = var.reserved_concurrent_executions
  vpc_config {
    subnet_ids         = var.private_subnet_ids
    security_group_ids = var.lambda_security_group_ids
  }
}

# logging configs

# error handling for retries

# container image function

# common dependencies layer

# function usingthe layer

