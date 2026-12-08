# cloudwatch log group

# cloudwatch logs policy

# attach logging policy

# lambda function

#trivy:ignore:AWS-0066
resource "aws_lambda_function" "lambda" {
  #checkov:skip=CKV_AWS_50: Lambda X-Ray 추적은 초기 구현 범위에서 제외
  #checkov:skip=CKV_AWS_116: API Gateway 동기 호출 Lambda로 DLQ 적용 대상이 아님
  #checkov:skip=CKV_AWS_272: Lambda 코드 서명은 추후 CI/CD 보안 강화 시 도입 예정

  for_each = var.functions

  function_name = "airline-${replace(each.key, "_", "-")}"

  filename         = each.value.deployment_package
  source_code_hash = filebase64sha256(each.value.deployment_package)

  role                           = local.lambda_role_arns[each.key]
  handler                        = each.value.handler
  runtime                        = var.runtime
  reserved_concurrent_executions = each.value.reserved_concurrent_executions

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

