# 기존 상태의 단일 인라인 정책을 선택적 리소스의 첫 인스턴스로 이전한다.
moved {
  from = aws_iam_role_policy.grafana_metrics
  to   = aws_iam_role_policy.grafana_metrics[0]
}

# 역할 자체와 신뢰 정책은 역할 소유자가 관리한다. 이 모듈은 이름이 지정된 정책 하나만 관리한다.
resource "aws_iam_role_policy" "grafana_metrics" {
  #checkov:skip=CKV_AWS_355:ListMetrics와 GetMetricData는 개별 Lambda나 큐 ARN으로 범위를 지정할 수 없다.

  count = var.manage_grafana_policy ? 1 : 0
  name  = "${var.name_prefix}-grafana-metrics"
  role  = var.grafana_role_name

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "cloudwatch:ListMetrics",
        "cloudwatch:GetMetricData",
        "cloudwatch:DescribeAlarms",
        "cloudwatch:DescribeAlarmsForMetric",
        "cloudwatch:DescribeAlarmHistory"
      ]
      Resource = "*"
    }]
  })
}
