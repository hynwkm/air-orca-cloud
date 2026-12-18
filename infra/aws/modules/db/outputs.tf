output "app_secret_arns" {
  description = "애플리케이션 DB 계정별 Secrets Manager ARN"
  # Consumers may query seat_hold as soon as their new code goes live.
  depends_on = [aws_lambda_invocation.db_init, aws_db_proxy_target.aurora]

  value = {
    read  = aws_secretsmanager_secret.app["orca_read"].arn
    write = aws_secretsmanager_secret.app["orca_write"].arn
    staff = aws_secretsmanager_secret.app["orca_staff"].arn
    repl  = aws_secretsmanager_secret.app["orca_repl"].arn
  }
}

output "bootstrap_admin_secret_arn" {
  value = aws_secretsmanager_secret.admin.arn
}

output "database_name" {
  value = aws_rds_cluster.db.database_name
}

# RDS Proxy Writer / 예약 처리 목적
output "proxy_writer_endpoint" {
  value = aws_db_proxy.orca.endpoint
}


# RDS Proxy Reader / 검색 목적
output "proxy_reader_endpoint" {
  value = aws_db_proxy_endpoint.reader.endpoint
}


# 클러스터 접속 주소 / 장애 시 승격될 경우 대비
output "writer_endpoint" {
  value = aws_rds_cluster.db.endpoint
}

output "reader_endpoint" {
  value = aws_rds_cluster.db.reader_endpoint
}

