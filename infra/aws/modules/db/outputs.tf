output "app_secret_arns" {
  description = "애플리케이션 DB 계정별 Secrets Manager ARN"

  value = {
    read  = aws_secretsmanager_secret.app["orca_read"].arn
    write = aws_secretsmanager_secret.app["orca_write"].arn
  }
}

output "database_name" {
  value = aws_rds_cluster.db.database_name
}
