# Deployment-time bootstrap. No public/API Gateway trigger, and no invocation on destroy.
locals {
  db_init_repo_root = abspath("${path.module}/../../../..")
  db_init_source_hash = sha256(join("", concat(
    [
      filesha256("${local.db_init_repo_root}/scripts/build.sh"),
      filesha256("${local.db_init_repo_root}/app/db-init/handler.py"),
      filesha256("${local.db_init_repo_root}/schema.sql"),
      filesha256("${local.db_init_repo_root}/seed.sql")
    ],
    [for name in sort(tolist(fileset("${local.db_init_repo_root}/app/db-init/grants", "*.sql"))) :
      filesha256("${local.db_init_repo_root}/app/db-init/grants/${name}")
    ]
  )))
}

resource "terraform_data" "db_init_build" {
  # Prepare every apply, including on a fresh PC or after deleting build/.
  # This does not invoke the database initializer on unchanged source.
  triggers_replace = [timestamp()]

  provisioner "local-exec" {
    working_dir = "${local.db_init_repo_root}/scripts"
    interpreter = var.db_init_build_interpreter
    command     = "bash build.sh"
  }
}

data "archive_file" "db_init" {
  type             = "zip"
  source_dir       = var.db_init_source_dir
  output_path      = "${var.db_init_source_dir}.zip"
  output_file_mode = "0644"

  # Read only after local-exec succeeds; no generated files are required at plan.
  depends_on = [terraform_data.db_init_build]
}

resource "aws_security_group" "db_init" {
  name        = "air-orca-db-init-sg"
  description = "Database initializer: Aurora and Secrets Manager only"
  vpc_id      = var.vpc_id

  egress {
    description     = "MySQL TLS connection to Aurora for database initialization"
    protocol        = "tcp"
    from_port       = 3306
    to_port         = 3306
    security_groups = [var.aurora_security_group_id]
  }

  egress {
    description     = "HTTPS access to the Secrets Manager VPC endpoint"
    protocol        = "tcp"
    from_port       = 443
    to_port         = 443
    security_groups = [var.endpoint_security_group_id]
  }
}

resource "aws_vpc_security_group_ingress_rule" "db_init_to_aurora" {
  description                  = "Allow database initialization from the bootstrap Lambda"
  security_group_id            = var.aurora_security_group_id
  referenced_security_group_id = aws_security_group.db_init.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_vpc_security_group_ingress_rule" "db_init_to_secrets" {
  description                  = "Allow bootstrap Lambda to read database secrets over HTTPS"
  security_group_id            = var.endpoint_security_group_id
  referenced_security_group_id = aws_security_group.db_init.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

resource "aws_cloudwatch_log_group" "db_init" {
  #checkov:skip=CKV_AWS_158:Customer-managed KMS keys excluded from initial lab scope, matching Lambda logs
  #checkov:skip=CKV_AWS_338:Development project retains logs for 30 days, matching other Lambda log groups
  name              = "/aws/lambda/air-orca-db-init"
  retention_in_days = 30
}

resource "aws_iam_role" "db_init" {
  name = "air-orca-db-init-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "db_init" {
  name = "initialize-air-orca-database"
  role = aws_iam_role.db_init.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = "secretsmanager:GetSecretValue"
      Resource = concat(
        [aws_secretsmanager_secret.admin.arn],
        [for secret in aws_secretsmanager_secret.app : secret.arn]
      )
    }]
  })
}

resource "aws_iam_role_policy_attachment" "db_init" {
  role       = aws_iam_role.db_init.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_lambda_function" "db_init" {
  #checkov:skip=CKV_AWS_50:X-Ray tracing excluded from initial implementation, matching application Lambdas
  #checkov:skip=CKV_AWS_116:Terraform invokes synchronously; failures are returned to apply, not an async queue
  #checkov:skip=CKV_AWS_173:Environment contains endpoint addresses and secret ARNs, never secret values
  #checkov:skip=CKV_AWS_272:Code signing deferred until a signing pipeline exists, matching application Lambdas
  function_name = "air-orca-db-init"
  role          = aws_iam_role.db_init.arn
  handler       = "handler.lambda_handler"
  runtime       = "python3.13"
  timeout       = 180
  memory_size   = 256

  # Only one deployment-time initializer may execute at a time.
  reserved_concurrent_executions = 1

  filename         = data.archive_file.db_init.output_path
  source_code_hash = data.archive_file.db_init.output_base64sha256

  vpc_config {
    subnet_ids         = var.private_db_subnet_ids
    security_group_ids = [aws_security_group.db_init.id]
  }

  environment {
    variables = {
      DB_HOST          = aws_rds_cluster.db.endpoint
      ADMIN_SECRET_ARN = aws_secretsmanager_secret.admin.arn
      REPLICATION_HOST = var.replication_host
      ACCOUNT_SECRET_ARNS = jsonencode({
        for name, secret in aws_secretsmanager_secret.app : name => secret.arn
      })
    }
  }

  depends_on = [
    aws_iam_role_policy.db_init,
    aws_iam_role_policy_attachment.db_init,
    aws_cloudwatch_log_group.db_init
  ]
}

resource "aws_lambda_invocation" "db_init" {
  function_name = aws_lambda_function.db_init.function_name
  input         = jsonencode({ operation = "initialize" })

  triggers = {
    source_hash      = local.db_init_source_hash
    cluster_resource = aws_rds_cluster.db.cluster_resource_id
    replication_host = var.replication_host
    secret_versions = sha256(jsonencode({
      admin = aws_secretsmanager_secret_version.admin.version_id
      app   = { for name, secret in aws_secretsmanager_secret_version.app : name => secret.version_id }
    }))
  }

  depends_on = [
    aws_rds_cluster_instance.second,
    aws_vpc_security_group_ingress_rule.db_init_to_aurora,
    aws_vpc_security_group_ingress_rule.db_init_to_secrets
  ]
}
