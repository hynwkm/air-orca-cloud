# lambda 리소스에 연결할 보안 그룹 ID를 출력한다.
output "lambda_security_group_id" {
  value = aws_security_group.lambda.id
}

# rds-proxy 리소스에 연결할 보안 그룹 ID를 출력한다.
output "rds_proxy_security_group_id" {
  value = aws_security_group.rds_proxy.id
}

# aurora 리소스에 연결할 보안 그룹 ID를 출력한다.
output "aurora_security_group_id" {
  value = aws_security_group.aurora.id
}

# endpoint 리소스에 연결할 보안 그룹 ID를 출력한다.
output "endpoint_security_group_id" {
  value = aws_security_group.endpoint.id
}

# Lambda 및 DB 담당자가 공유할 보안 그룹 ID를 한 번에 출력한다.
output "security_group_ids" {
  value = {
    lambda    = aws_security_group.lambda.id
    rds_proxy = aws_security_group.rds_proxy.id
    aurora    = aws_security_group.aurora.id
    endpoint  = aws_security_group.endpoint.id
  }
}
