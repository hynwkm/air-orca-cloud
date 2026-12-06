# 루트에서 전달한 AWS provider의 계정과 리전을 조회해 권한 대상 ARN을 구성한다.
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  region  = data.aws_region.current.name
  account = data.aws_caller_identity.current.account_id

  # 조회·워커만 VPC 안에서 DB Proxy에 접근한다.
  vpc_access = {
    Effect = "Allow"
    Action = [
      "ec2:CreateNetworkInterface", "ec2:DescribeNetworkInterfaces", "ec2:DescribeSubnets",
      "ec2:DeleteNetworkInterface", "ec2:AssignPrivateIpAddresses", "ec2:UnassignPrivateIpAddresses"
    ]
    Resource = "*"
  }
  # IAM 토큰으로 Proxy에 접속할 때 조회·워커가 각자 지정된 MySQL 계정만 사용할 수 있게 한다.
  db_access = { for task, user in var.db_users : task => {
    Effect   = "Allow"
    Action   = "rds-db:connect"
    Resource = "arn:aws:rds-db:${local.region}:${local.account}:dbuser:${var.proxy_resource_id}/${user}"
  } }

  # 예약 FIFO 큐에서 접수 함수는 전송하고, 워커는 메시지를 받아 처리 후 삭제한다.
  sqs_access = { for task, actions in {
    intake = ["sqs:SendMessage"]
    worker = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
    } : task => {
    Effect = "Allow", Action = actions, Resource = var.booking_queue_arn
  } }
  # 큐가 고객 관리형 KMS 키를 사용할 때 SQS를 통한 키 사용을 허용한다.
  queue_key_access = { for task, actions in {
    intake = ["kms:GenerateDataKey", "kms:Decrypt"]
    worker = ["kms:Decrypt"]
    } : task => {
    Effect    = "Allow", Action = actions, Resource = var.queue_kms_key_arn
    Condition = { StringEquals = { "kms:ViaService" = "sqs.${local.region}.amazonaws.com" } }
  } }

  # lookup(조회), intake(접수), worker(처리)에 필요한 권한을 각각 묶는다.
  permissions = {
    lookup = [local.vpc_access, local.db_access.lookup]
    intake = concat([local.sqs_access.intake], var.queue_kms_key_arn == null ? [] : [local.queue_key_access.intake])
    worker = concat([local.vpc_access, local.db_access.worker, local.sqs_access.worker], var.queue_kms_key_arn == null ? [] : [local.queue_key_access.worker])
  }
}

# Lambda 서비스가 수임할 수 있는 실행 역할을 함수별로 하나씩 만든다.
resource "aws_iam_role" "lambda" {
  for_each = toset(["lookup", "intake", "worker"])
  name     = "${var.name_prefix}-${each.key}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

# 각 역할에 자기 함수의 로그 그룹 쓰기 권한과 위에서 정한 업무 권한을 함께 붙인다.
resource "aws_iam_role_policy" "lambda" {
  for_each = aws_iam_role.lambda
  role     = each.value.name
  name     = "execution"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([{
      Effect = "Allow"
      Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = [
        "arn:aws:logs:${local.region}:${local.account}:log-group:/aws/lambda/${var.function_names[each.key]}",
        "arn:aws:logs:${local.region}:${local.account}:log-group:/aws/lambda/${var.function_names[each.key]}:*"
      ]
    }], local.permissions[each.key])
  })
}
