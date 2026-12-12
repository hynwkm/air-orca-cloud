# cloudwatch log group

# cloudwatch logs policy

# attach logging policy

# lambda function

#trivy:ignore:AWS-0066
resource "aws_lambda_function" "lambda" {
  #checkov:skip=CKV_AWS_50: Lambda X-Ray 추적은 초기 구현 범위에서 제외
  #checkov:skip=CKV_AWS_116: API Gateway 동기 호출 Lambda로 DLQ 적용 대상이 아님
  #checkov:skip=CKV_AWS_272: Lambda 코드 서명은 추후 CI/CD 보안 강화 시 도입 예정
  #checkov:skip=CKV_AWS_173: 환경변수는 비밀값 없이 접속 정보와 Secret ARN만 포함하며 AWS 관리형 KMS 기본 암호화 사용

  # DB 연결용 환경변수
  dynamic "environment" {
    for_each = contains(keys(var.db_connections), each.key) ? [
      var.db_connections[each.key]
    ] : []
  
    content {
      variables = {
        DB_HOST       = environment.value.host
        DB_PORT       = "3306"
        DB_NAME       = environment.value.database
        DB_SECRET_ARN = environment.value.secret_arn
      }
    }
  }


  for_each = var.functions

  layers = [aws_lambda_layer_version.common_dependencies]

  function_name = "airline-${replace(each.key, "_", "-")}"
  role          = local.lambda_role_arns[each.key]
  handler       = each.value.handler
  runtime       = var.runtime
  timeout       = each.value.timeout

  filename         = each.value.deployment_package
  source_code_hash = filebase64sha256(each.value.deployment_package)

  reserved_concurrent_executions = each.value.reserved_concurrent_executions

  vpc_config {
    subnet_ids         = var.private_subnet_ids
    security_group_ids = var.lambda_security_group_ids
  }

  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.lambda[each.key].name
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda
  ]
}

resource "aws_lambda_event_source_mapping" "process_reservation" {
  event_source_arn = var.reservation_queue_arn
  function_name    = aws_lambda_function.lambda["process_reservation"].arn

  batch_size = 1

  enabled = true
}

resource "aws_lambda_layer_version" "common_dependencies" {
  layer_name          = "airline-common-dependencies"
  filename            = var.common_layer_package
  source_code_hash    = filebase64sha256(var.common_layer_package)
  compatible_runtimes = [var.runtime]

}

# function usingthe layer

