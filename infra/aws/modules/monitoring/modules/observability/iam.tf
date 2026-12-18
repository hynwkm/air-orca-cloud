# ==============================================================================
# [관측성 모듈 - Grafana IAM 정책] 온프레미스/컨테이너 Grafana용 CloudWatch 읽기 권한
# - 역할 자체와 신뢰 정책(AssumeRole)은 Grafana 인프라 소유자가 관리한다.
# - 이 모듈은 해당 역할에 지표/알람 조회용 인라인 정책 1개만 부착·갱신한다.
# ==============================================================================

# 상태 마이그레이션: 기존 단일 인라인 정책을 count 기반 선택적 리소스([0])로 안전하게 이전한다.
moved {
  from = aws_iam_role_policy.grafana_metrics
  to   = aws_iam_role_policy.grafana_metrics[0]
}

resource "aws_iam_role_policy" "grafana_metrics" {
  #checkov:skip=CKV_AWS_355:CloudWatch 지표·알람 조회 및 리전 목록 조회 액션은 리소스 ARN 제한을 지원하지 않아 * 지정이 필요함
  count = var.manage_grafana_policy ? 1 : 0
  name  = "${var.name_prefix}-grafana-metrics"
  role  = var.grafana_role_name

  lifecycle {
    precondition {
      condition     = !var.manage_grafana_policy || (var.grafana_role_name != null && can(regex("^[a-zA-Z0-9+=,.@_-]{1,64}$", var.grafana_role_name)))
      error_message = "manage_grafana_policy가 true이면 유효한 grafana_role_name을 지정해야 합니다."
    }
  }

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([{
      Effect = "Allow"
      Action = [
        "cloudwatch:ListMetrics",
        "cloudwatch:GetMetricData",
        "cloudwatch:DescribeAlarms",
        "cloudwatch:DescribeAlarmsForMetric",
        "cloudwatch:DescribeAlarmHistory",
        "ec2:DescribeRegions"
      ]

      # ListMetrics, GetMetricData, DescribeAlarms*, DescribeRegions 액션은 AWS IAM 구조상 특정 리소스 ARN으로 제한할 수 없다.
      Resource = "*"
      }], length(var.grafana_log_group_arns) == 0 ? [] : [{
      Effect = "Allow"
      Action = [
        "logs:DescribeLogGroups",
        "logs:GetLogEvents",
        "logs:FilterLogEvents",
        "logs:StartQuery",
        "logs:StopQuery",
        "logs:GetQueryResults"
      ]
      Resource = flatten([
        for arn in distinct(var.grafana_log_group_arns) : [arn, "${arn}:*"]
      ])
    }])
  })
}
