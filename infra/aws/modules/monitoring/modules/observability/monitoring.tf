# ==============================================================================
# [관측성 모듈 - CloudWatch 알람] Lambda 실행 오류 및 예약 DLQ 적체 감시
# - 기본 감시: 예약 워커 Lambda Errors, 예약 DLQ 가시 메시지 수
# - 추가 감시: additional_function_names에 lookup/intake 지정 시 함수별 알람 자동 생성
# ==============================================================================

# 상태 마이그레이션: 기존 단일 워커 알람을 for_each 맵의 "worker" 키로 파괴 없이 연결한다.
moved {
  from = aws_cloudwatch_metric_alarm.booking_errors
  to   = aws_cloudwatch_metric_alarm.booking_errors["worker"]
}

# 1분간 Lambda 실행 오류(Errors) 합계가 1건 이상이면 즉시 ALARM 상태로 전환한다.
# 참고: 함수 내부에서 정상 반환한 비즈니스 거절은 Errors로 집계되지 않으므로 애플리케이션 로그/DLQ와 함께 확인한다.
resource "aws_cloudwatch_metric_alarm" "booking_errors" {
  for_each            = merge(var.additional_function_names, { worker = var.booking_function_name })
  alarm_name          = each.key == "worker" ? "${var.name_prefix}-booking-lambda-errors" : "${var.name_prefix}-booking-${each.key}-lambda-errors"
  alarm_description   = each.key == "worker" ? "예약 처리 Lambda의 실행 오류를 확인하세요." : "예약 ${each.key} Lambda의 실행 오류를 확인하세요."
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  dimensions          = { FunctionName = each.value }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"

  # 트래픽이 없어 지표가 수집되지 않은 구간은 정상(notBreaching)으로 간주한다.
  treat_missing_data = "notBreaching"
  alarm_actions      = var.alarm_topic_arns
}

# 예약 DLQ에 재처리가 필요한 메시지(ApproximateNumberOfMessagesVisible)가 1건 이상 쌓이면 경보를 울린다.
resource "aws_cloudwatch_metric_alarm" "booking_dlq" {
  alarm_name          = "${var.name_prefix}-booking-dlq-visible"
  alarm_description   = "예약 DLQ에 재처리가 필요한 메시지가 있습니다."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = var.booking_dlq_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns
}

# ------------------------------------------------------------------------------
# 아래는 Air Orca 설계 가이드(11~12쪽)의 선택적 확장 알람이다.
# 관련 입력을 지정하거나 옵션을 켠 경우에만 생성되므로 기본 2개(또는 4개) 구성을 깨지 않는다.
# ------------------------------------------------------------------------------
locals {
  monitored_functions = merge(var.additional_function_names, { worker = var.booking_function_name })

  throttle_matrix = var.enable_lambda_throttle_alarms ? merge([
    for role_key, fn in local.monitored_functions : {
      "${role_key}-warn" = { role_key = role_key, fn = fn, severity = "warn", period = 300, eval_periods = 1 }
      "${role_key}-crit" = { role_key = role_key, fn = fn, severity = "crit", period = 60, eval_periods = 3 }
    }
  ]...) : {}

  queue_age_levels = var.booking_queue_name == null ? {} : {
    warn = { threshold = 10, desc = "예약 FIFO 큐 최장 대기시간이 2분 연속 10초를 초과했습니다(주의)." }
    crit = { threshold = 30, desc = "예약 FIFO 큐 최장 대기시간이 2분 연속 30초를 초과했습니다(심각)." }
  }

  aurora_total_bytes = var.aurora_instance_memory_gib * 1024 * 1024 * 1024

  aurora_cpu_matrix = merge([
    for role_key, id in var.aurora_instance_ids : {
      "${role_key}-warn" = { role_key = role_key, id = id, severity = "warn", eval_periods = 10, threshold = 70 }
      "${role_key}-crit" = { role_key = role_key, id = id, severity = "crit", eval_periods = 5, threshold = 85 }
    }
  ]...)

  aurora_mem_matrix = merge([
    for role_key, id in var.aurora_instance_ids : {
      "${role_key}-warn" = { role_key = role_key, id = id, severity = "warn", eval_periods = 10, threshold = floor(local.aurora_total_bytes * 0.15) }
      "${role_key}-crit" = { role_key = role_key, id = id, severity = "crit", eval_periods = 5, threshold = floor(local.aurora_total_bytes * 0.08) }
    }
  ]...)

  rds_proxy_levels = var.rds_proxy_name == null ? {} : {
    warn = { threshold = 70, desc = "RDS Proxy 연결 사용률이 5분간 70% 이상입니다(주의)." }
    crit = { threshold = 85, desc = "RDS Proxy 연결 사용률이 5분간 85% 이상입니다(심각)." }
  }

  api_5xx_levels = var.api_gateway == null ? {} : {
    warn = { threshold = 1, desc = "API Gateway 5XX 오류율이 5분간 1% 이상입니다(100표본 이상, 주의)." }
    crit = { threshold = 3, desc = "API Gateway 5XX 오류율이 5분간 3% 이상입니다(100표본 이상, 심각)." }
  }

  api_latency_levels = var.api_gateway == null ? {} : {
    warn = { threshold = 1000, desc = "API Gateway p95 응답시간이 5분간 1초를 초과했습니다(주의)." }
    crit = { threshold = 2000, desc = "API Gateway p95 응답시간이 5분간 2초를 초과했습니다(심각)." }
  }
}

# Lambda 동시 실행 제한(Throttles): 주의(5분 합계 >= 1), 심각(1분 >= 1, 3분 연속)
resource "aws_cloudwatch_metric_alarm" "lambda_throttles" {
  for_each            = local.throttle_matrix
  alarm_name          = "${var.name_prefix}-${each.value.role_key}-lambda-throttles-${each.value.severity}"
  alarm_description   = "${each.value.fn} Lambda Throttles 발생(${each.value.severity})."
  namespace           = "AWS/Lambda"
  metric_name         = "Throttles"
  dimensions          = { FunctionName = each.value.fn }
  statistic           = "Sum"
  period              = each.value.period
  evaluation_periods  = each.value.eval_periods
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns
}

# 원본 예약 FIFO 큐 최장 대기시간: 주의(10초 초과 2분), 심각(30초 초과 2분)
resource "aws_cloudwatch_metric_alarm" "booking_queue_age" {
  for_each            = local.queue_age_levels
  alarm_name          = "${var.name_prefix}-booking-queue-age-${each.key}"
  alarm_description   = each.value.desc
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateAgeOfOldestMessage"
  dimensions          = { QueueName = var.booking_queue_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns
}

# Aurora MySQL 인스턴스(Writer/Reader) CPU: 주의(70% 10분), 심각(85% 5분)
resource "aws_cloudwatch_metric_alarm" "aurora_cpu" {
  for_each            = local.aurora_cpu_matrix
  alarm_name          = "${var.name_prefix}-aurora-${each.value.role_key}-cpu-${each.value.severity}"
  alarm_description   = "Aurora ${each.value.role_key}(${each.value.id}) CPU 사용률이 ${each.value.threshold}% 이상입니다."
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  dimensions          = { DBInstanceIdentifier = each.value.id }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = each.value.eval_periods
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns
}

# Aurora MySQL 인스턴스(Writer/Reader) FreeableMemory: 주의(15% 미만 10분), 심각(8% 미만 5분)
resource "aws_cloudwatch_metric_alarm" "aurora_memory" {
  for_each            = local.aurora_mem_matrix
  alarm_name          = "${var.name_prefix}-aurora-${each.value.role_key}-free-memory-${each.value.severity}"
  alarm_description   = "Aurora ${each.value.role_key}(${each.value.id}) 가용 메모리가 임계치 미만입니다(${each.value.severity})."
  namespace           = "AWS/RDS"
  metric_name         = "FreeableMemory"
  dimensions          = { DBInstanceIdentifier = each.value.id }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = each.value.eval_periods
  threshold           = each.value.threshold
  comparison_operator = "LessThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns
}

# RDS Proxy 연결 사용률(DatabaseConnections / MaxDatabaseConnectionsAllowed * 100): 주의(70% 5분), 심각(85% 5분)
resource "aws_cloudwatch_metric_alarm" "rds_proxy_connections" {
  for_each            = local.rds_proxy_levels
  alarm_name          = "${var.name_prefix}-rds-proxy-connections-${each.key}"
  alarm_description   = each.value.desc
  evaluation_periods  = 5
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns

  metric_query {
    id          = "e1"
    expression  = "IF(m2 > 0, (m1 / m2) * 100, 0)"
    label       = "RDS Proxy Connection Utilization (%)"
    return_data = true
  }

  metric_query {
    id = "m1"
    metric {
      namespace   = "AWS/RDS"
      metric_name = "DatabaseConnections"
      period      = 60
      stat        = "Maximum"
      dimensions  = { ProxyName = var.rds_proxy_name }
    }
  }

  metric_query {
    id = "m2"
    metric {
      namespace   = "AWS/RDS"
      metric_name = "MaxDatabaseConnectionsAllowed"
      period      = 60
      stat        = "Minimum"
      dimensions  = { ProxyName = var.rds_proxy_name }
    }
  }
}

# API Gateway REST API 5XX 오류율(5분 100표본 이상 시 1%/3%)
resource "aws_cloudwatch_metric_alarm" "api_gateway_5xx_rate" {
  for_each            = local.api_5xx_levels
  alarm_name          = "${var.name_prefix}-apigw-5xx-rate-${each.key}"
  alarm_description   = each.value.desc
  evaluation_periods  = 1
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns

  # 5XX 오류율은 5분간 요청 표본이 100건 이상일 때만 계산하고, 표본 미만 구간은 0(%)으로 처리한다.
  metric_query {
    id          = "e1"
    expression  = "IF(m2 >= 100, (m1 / m2) * 100, 0)"
    label       = "API Gateway 5XX Error Rate (%)"
    return_data = true
  }

  metric_query {
    id = "m1"
    metric {
      namespace   = "AWS/ApiGateway"
      metric_name = "5XXError"
      period      = 300
      stat        = "Sum"
      dimensions  = { ApiName = var.api_gateway.api_name, Stage = var.api_gateway.stage }
    }
  }

  metric_query {
    id = "m2"
    metric {
      namespace   = "AWS/ApiGateway"
      metric_name = "Count"
      period      = 300
      stat        = "Sum"
      dimensions  = { ApiName = var.api_gateway.api_name, Stage = var.api_gateway.stage }
    }
  }
}

# API Gateway REST API Latency p95: 주의(1초 초과 5분), 심각(2초 초과 5분)
resource "aws_cloudwatch_metric_alarm" "api_gateway_latency_p95" {
  for_each            = local.api_latency_levels
  alarm_name          = "${var.name_prefix}-apigw-latency-p95-${each.key}"
  alarm_description   = each.value.desc
  namespace           = "AWS/ApiGateway"
  metric_name         = "Latency"
  dimensions          = { ApiName = var.api_gateway.api_name, Stage = var.api_gateway.stage }
  extended_statistic  = "p95"
  period              = 300
  evaluation_periods  = 1
  threshold           = each.value.threshold
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = var.alarm_topic_arns
}
