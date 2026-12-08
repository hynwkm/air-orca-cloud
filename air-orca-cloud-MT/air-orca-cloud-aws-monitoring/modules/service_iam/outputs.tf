# ==============================================================================
# [서비스 IAM 모듈 - 출력값] Lambda 및 DB 담당자에게 전달할 실행 역할 ARN
# - depends_on: 역할만 생성된 상태에서 Lambda/Proxy가 배포되어 권한 오류(AccessDenied)가 나지 않도록
#   인라인 정책 연결이 완료된 뒤에 ARN을 반환하도록 순서를 보장한다.
# ==============================================================================

# 조회(lookup) Lambda 리소스의 role 속성에 연결한다.
output "lookup_lambda_role_arn" {
  description = "예약 조회 Lambda용 IAM 실행 역할 ARN"
  value       = aws_iam_role.lambda["lookup"].arn
  depends_on  = [aws_iam_role_policy.lambda]
}

# 접수(intake) Lambda 리소스의 role 속성에 연결한다.
output "intake_lambda_role_arn" {
  description = "예약 접수 Lambda용 IAM 실행 역할 ARN"
  value       = aws_iam_role.lambda["intake"].arn
  depends_on  = [aws_iam_role_policy.lambda]
}

# 워커(worker) Lambda 리소스의 role 속성에 연결한다.
output "worker_lambda_role_arn" {
  description = "예약 처리 워커 Lambda용 IAM 실행 역할 ARN"
  value       = aws_iam_role.lambda["worker"].arn
  depends_on  = [aws_iam_role_policy.lambda]
}

# RDS Proxy 리소스의 role_arn 속성에 연결한다.
output "rds_proxy_role_arn" {
  description = "RDS Proxy가 Secrets Manager를 조회할 때 사용할 IAM 역할 ARN"
  value       = aws_iam_role.proxy.arn
  depends_on  = [aws_iam_role_policy.proxy]
}
