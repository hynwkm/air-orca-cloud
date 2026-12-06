# 기존 단일 워커 알람을 같은 AWS 알람에 연결한다. 조회·접수만 새 항목이 된다.
moved {
  from = aws_cloudwatch_metric_alarm.booking_errors
  to   = aws_cloudwatch_metric_alarm.booking_errors["worker"]
}

# 주소는 고정된 업무 키, 지표 차원은 실제 Lambda 이름을 사용한다.
# 각 함수의 1분 Errors 합계가 1 이상이면 해당 함수의 알람만 울린다.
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

  # 호출이 없어 지표가 들어오지 않은 구간은 오류로 세지 않는다.
  treat_missing_data = "notBreaching"
  alarm_actions      = var.alarm_topic_arns
}

# 예약 DLQ에서 처리 대기 중인 메시지 수의 1분 최댓값이 1 이상이면 경보로 전환한다.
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
