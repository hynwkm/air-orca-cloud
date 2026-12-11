locals {
  lambda_role_arns = {
    search_flights        = aws_iam_role.search_flights.arn
    get_seat_availability = aws_iam_role.get_seat_availability.arn
    create_reservation    = aws_iam_role.create_reservation.arn
    process_reservation   = aws_iam_role.process_reservation.arn
    handle_payment        = aws_iam_role.handle_payment.arn
  }
}

#trivy:ignore:AWS-0066
resource "aws_lambda_function" "lambda" {
  #checkov:skip=CKV_AWS_50: Lambda X-Ray 추적은 초기 구현 범위에서 제외
  #checkov:skip=CKV_AWS_116: API Gateway 동기 호출 Lambda로 DLQ 적용 대상이 아님
  #checkov:skip=CKV_AWS_272: Lambda 코드 서명은 추후 CI/CD 보안 강화 시 도입 예정

  for_each = var.functions

  layers = [aws_lambda_layer_version.common_dependencies.arn]

  function_name = "${var.project_name}-${replace(each.key, "_", "-")}"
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
  layer_name          = "${var.project_name}-common-dependencies"
  filename            = var.common_layer_package
  source_code_hash    = filebase64sha256(var.common_layer_package)
  compatible_runtimes = [var.runtime]

}

# function usingthe layer

