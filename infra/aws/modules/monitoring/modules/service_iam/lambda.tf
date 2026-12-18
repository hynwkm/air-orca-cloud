# ==============================================================================
# [서비스 IAM 모듈 - Lambda 역할] 업무별 최소 권한(Least Privilege) 실행 역할 3종
# - lookup(조회): 자체 로그 + VPC ENI + 조회용 DB 계정 rds-db:connect
# - intake(접수): 자체 로그 + 예약 FIFO 큐 SendMessage (+ 선택적 KMS)
# - worker(처리): 자체 로그 + VPC ENI + 워커용 DB 계정 rds-db:connect + 큐 수신/삭제 (+ 선택적 KMS)
# ==============================================================================

# 현재 provider의 AWS 계정 ID를 조회하고, 리전은 예약 FIFO 큐 ARN에서 추출해 AWS Provider 5.x/6.x 모두 경고 없이 호환한다.
data "aws_caller_identity" "current" {}

locals {
  region  = split(":", var.booking_queue_arn)[3]
  account = data.aws_caller_identity.current.account_id

  # VPC 내부에 배치되는 조회·워커 Lambda가 ENI를 생성·조회·삭제할 수 있도록 허용한다.
  vpc_access = {
    Effect = "Allow"
    Action = [
      "ec2:CreateNetworkInterface", "ec2:DescribeNetworkInterfaces", "ec2:DescribeSubnets",
      "ec2:DeleteNetworkInterface", "ec2:AssignPrivateIpAddresses", "ec2:UnassignPrivateIpAddresses"
    ]
    Resource = "*"
  }

  # IAM 인증 토큰으로 RDS Proxy에 접속할 때 각 함수가 지정된 MySQL 계정만 사용하도록 제한한다.
  db_access = { for task, user in var.db_users : task => {
    Effect   = "Allow"
    Action   = "rds-db:connect"
    Resource = "arn:aws:rds-db:${local.region}:${local.account}:dbuser:${var.proxy_resource_id}/${user}"
  } }

  # 예약 FIFO 큐 권한 분리: 접수 함수는 메시지 전송만, 워커 함수는 수신·삭제·속성 조회만 허용한다.
  sqs_access = { for task, actions in {
    intake = ["sqs:SendMessage"]
    worker = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
    } : task => {
    Effect = "Allow", Action = actions, Resource = var.booking_queue_arn
  } }

  # SQS 큐가 고객 관리형 KMS 키를 쓸 때, kms:ViaService 조건으로 SQS를 경유한 암·복호화만 허용한다.
  queue_key_access = { for task, actions in {
    intake = ["kms:GenerateDataKey", "kms:Decrypt"]
    worker = ["kms:Decrypt"]
    } : task => {
    Effect    = "Allow", Action = actions, Resource = var.queue_kms_key_arn
    Condition = { StringEquals = { "kms:ViaService" = "sqs.${local.region}.amazonaws.com" } }
  } }

  # 역할별 로그 그룹 대상 함수 목록: lookup 역할을 여러 조회 Lambda가 공유할 수 있다.
  log_function_names = {
    lookup = concat([var.function_names["lookup"]], var.extra_lookup_function_names)
    intake = [var.function_names["intake"]]
    worker = [var.function_names["worker"]]
  }

  # 역할별 업무 권한 조합 (순서가 고정되어 반복 plan 시 불필요한 변경이 발생하지 않는다)
  permissions = {
    lookup = [local.vpc_access, local.db_access["lookup"]]
    intake = concat([local.sqs_access["intake"]], var.queue_kms_key_arn == null ? [] : [local.queue_key_access["intake"]])
    worker = concat([local.vpc_access, local.db_access["worker"], local.sqs_access["worker"]], var.queue_kms_key_arn == null ? [] : [local.queue_key_access["worker"]])
  }
}

# Lambda 서비스가 수임(AssumeRole)할 수 있는 실행 역할을 함수 구분별로 생성한다.
resource "aws_iam_role" "lambda" {
  for_each = toset(["lookup", "intake", "worker"])
  name     = "${var.name_prefix}-${each.key}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "lambda.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

# 각 역할에 자신의 Lambda 로그 그룹(/aws/lambda/<함수명>) 쓰기 권한과 위에서 정의한 업무 권한을 부착한다.
resource "aws_iam_role_policy" "lambda" {
  for_each = aws_iam_role.lambda
  role     = each.value.name
  name     = "execution"

  lifecycle {
    precondition {
      condition     = var.queue_kms_key_arn == null || split(":", var.queue_kms_key_arn)[3] == local.region
      error_message = "queue_kms_key_arn은 booking_queue_arn과 같은 AWS 리전에 있어야 합니다."
    }
    precondition {
      condition     = length(setintersection(toset(values(var.function_names)), toset(var.extra_lookup_function_names))) == 0
      error_message = "extra_lookup_function_names는 function_names(lookup·intake·worker)와 중복될 수 없습니다."
    }
  }

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([{
      Effect = "Allow"
      Action = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
      Resource = flatten([
        for fn in local.log_function_names[each.key] : [
          "arn:aws:logs:${local.region}:${local.account}:log-group:/aws/lambda/${fn}",
          "arn:aws:logs:${local.region}:${local.account}:log-group:/aws/lambda/${fn}:*"
        ]
      ])
    }], local.permissions[each.key])
  })
}
