locals {
  lambda_role_arns = {
    search_flights        = aws_iam_role.search_flights.arn
    get_seat_availability = aws_iam_role.get_seat_availability.arn
    create_reservation    = aws_iam_role.create_reservation.arn
    process_reservation   = aws_iam_role.process_reservation.arn
    expire_seat_holds     = aws_iam_role.expire_seat_holds.arn
    handle_payment        = aws_iam_role.handle_payment.arn
  }
}


# Keep this key stable across deployments and FIFO retries. Only its ARN and
# version are passed to the producer. The key itself stays out of Terraform state.
resource "aws_secretsmanager_secret" "reservation_token" {
  #checkov:skip=CKV_AWS_149:This lab uses the AWS managed Secrets Manager key for encryption.
  #checkov:skip=CKV2_AWS_57:Reservation retries require a stable signing key until version-aware rotation is implemented.
  name_prefix = "${var.project_name}/reservation-token-"
}

ephemeral "random_password" "reservation_token" {
  length  = 48
  special = false
}

resource "aws_secretsmanager_secret_version" "reservation_token" {
  secret_id                = aws_secretsmanager_secret.reservation_token.id
  secret_string_wo         = ephemeral.random_password.reservation_token.result
  secret_string_wo_version = 1
}

#trivy:ignore:AWS-0066
resource "aws_lambda_function" "lambda" {
  #checkov:skip=CKV_AWS_50: Lambda X-Ray tracing excluded from initial implementation
  #checkov:skip=CKV_AWS_115:계정의 동시 실행 용량 제한으로 예약 동시 실행 설정이 불가능함.
  #checkov:skip=CKV_AWS_116: Synchronous API Gateway Lambdas do not require DLQs
  #checkov:skip=CKV_AWS_272: Code signing planned for future CI/CD security improvements
  #checkov:skip=CKV_AWS_173: Environment variables contain no secret values

  for_each = var.functions

  # Function configuration
  function_name = "${var.project_name}-${replace(each.key, "_", "-")}"
  role          = local.lambda_role_arns[each.key]
  handler       = each.value.handler
  runtime       = var.runtime
  timeout       = each.value.timeout
  memory_size   = each.value.memory_size

  # Deployment package
  filename         = each.value.deployment_package
  source_code_hash = filebase64sha256(each.value.deployment_package)
  layers           = [aws_lambda_layer_version.common_dependencies.arn]

  # Concurrency configuration
  # reserved_concurrent_executions = each.value.reserved_concurrent_executions

  # Database connection configuration

  # Environment variables
  dynamic "environment" {
    for_each = [merge(
      contains(keys(var.db_connections), each.key) ? {
        DB_HOST       = var.db_connections[each.key].host
        DB_PORT       = "3306"
        DB_NAME       = var.db_connections[each.key].database
        DB_SECRET_ARN = var.db_connections[each.key].secret_arn
      } : {},

      contains(
        ["create_reservation", "handle_payment"],
        each.key
        ) ? {
        RESERVATION_QUEUE_URL = var.reservation_queue_url
      } : {},

      each.key == "create_reservation" ? {
        TOKEN_KEY_ARN     = aws_secretsmanager_secret.reservation_token.arn
        TOKEN_KEY_VERSION = aws_secretsmanager_secret_version.reservation_token.version_id
      } : {}
    )]

    content {
      variables = environment.value
    }
  }


  # VPC configuration
  vpc_config {
    subnet_ids         = var.private_subnet_ids
    security_group_ids = var.lambda_security_group_ids
  }

  # Logging configuration
  logging_config {
    log_format = "JSON"
    log_group  = aws_cloudwatch_log_group.lambda[each.key].name
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda,
    aws_iam_role_policy_attachment.search_flights,
    aws_iam_role_policy_attachment.get_seat_availability,
    aws_iam_role_policy_attachment.create_reservation,
    aws_iam_role_policy.create_reservation,
    aws_iam_role_policy_attachment.process_reservation,
    aws_iam_role_policy_attachment.expire_seat_holds,
    aws_iam_role_policy.expire_seat_holds,
    aws_iam_role_policy_attachment.handle_payment_logs,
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

