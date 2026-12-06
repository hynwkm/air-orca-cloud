# 팀 루트가 이 ARN을 조회 Lambda의 role에 전달한다. depends_on은 실행 정책 연결까지 배포 순서에 포함한다.
output "lookup_lambda_role_arn" {
  value      = aws_iam_role.lambda["lookup"].arn
  depends_on = [aws_iam_role_policy.lambda]
}

# 예약 요청을 FIFO 큐에 보내는 접수 Lambda의 role에 연결한다.
output "intake_lambda_role_arn" {
  value      = aws_iam_role.lambda["intake"].arn
  depends_on = [aws_iam_role_policy.lambda]
}

# 예약 큐를 소비하고 DB에 예약을 확정하는 워커 Lambda의 role에 연결한다.
output "worker_lambda_role_arn" {
  value      = aws_iam_role.lambda["worker"].arn
  depends_on = [aws_iam_role_policy.lambda]
}

# DB 담당자가 RDS Proxy의 role_arn에 연결한다.
output "rds_proxy_role_arn" {
  value      = aws_iam_role.proxy.arn
  depends_on = [aws_iam_role_policy.proxy]
}
