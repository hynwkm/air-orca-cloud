data "aws_rds_engine_version" "mysql" {
  engine                 = "aurora-mysql"
  parameter_group_family = "aurora-mysql8.0"
  default_only           = false
  latest                 = true
}



# Aurora MySQL 감사 로그 설정
resource "aws_rds_cluster_parameter_group" "db" {
  name   = "air-orca-cluster-parameter-group"
  family = "aurora-mysql8.0"

  # 감사 로그 활성화
  parameter {
    name  = "server_audit_logging"
    value = "1"
  }

  # DB 접속 및 테이블 구조 변경 기록
  parameter {
    name  = "server_audit_events"
    value = "CONNECT,QUERY_DDL"
  }

  # 느린 SQL 쿼리 기록
  parameter {
    name  = "slow_query_log"
    value = "1"
  }

  # 로그를 파일 형태로 기록
  parameter {
    name  = "log_output"
    value = "FILE"
  }

  # binlog 파라미터 추가
  parameter {
    name         = "binlog_format"
    value        = "ROW"
    apply_method = "pending-reboot"
  }
}



# Aurora 클러스터 생성
resource "aws_rds_cluster" "db" {


  #checkov:skip=CKV_AWS_326:Backtrack excluded from CDC demonstration
  #checkov:skip=CKV_AWS_327:Using AWS managed KMS key
  #checkov:skip=CKV_AWS_162:Using Secrets Manager password authentication
  #checkov:skip=CKV2_AWS_8:Using native Aurora automated backups
  #checkov:skip=CKV_AWS_139:Temporary lab requires Terraform teardown


  cluster_identifier = "air-orca-cluster"
  engine             = "aurora-mysql"
  engine_version     = data.aws_rds_engine_version.mysql.version
  storage_type       = "aurora" # Aurora Standard

  database_name              = "airline"
  master_username            = "orcaadmin"
  master_password_wo         = var.db_password
  master_password_wo_version = 1

  db_subnet_group_name    = aws_db_subnet_group.db.name
  vpc_security_group_ids  = [var.aurora_security_group_id]
  backup_retention_period = 7


  # ===== 여기부터 추가 =====
  # DB 스토리지 암호화
  storage_encrypted = true

  # 실수로 인한 DB 삭제 방지
  deletion_protection = false

  # 스냅샷 생성 시 기존 태그 복사
  copy_tags_to_snapshot = true

  # 앞에서 생성한 파라미터 그룹 연결
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.db.name

  # CloudWatch Logs로 로그 전송
  enabled_cloudwatch_logs_exports = [
    "audit",
    "error",
    "general",
    "slowquery"
  ]
  # ===== 여기까지 추가 =====


  final_snapshot_identifier = "air-orca-final"
}

# Writer / 조회와 예약 변경 처리
resource "aws_rds_cluster_instance" "first" {


  #checkov:skip=CKV_AWS_118:Enhanced monitoring excluded from lab scope
  #checkov:skip=CKV_AWS_353:Performance Insights excluded from lab scope


  identifier          = "air-orca-db-1"
  cluster_identifier  = aws_rds_cluster.db.id
  engine              = aws_rds_cluster.db.engine
  engine_version      = aws_rds_cluster.db.engine_version
  instance_class      = "db.t4g.medium"
  availability_zone   = var.db_availability_zones[0]
  publicly_accessible = false

  auto_minor_version_upgrade = true # 자동 업데이트
}

# Reader / 읽기와 장애 시 승격
# 콘솔의 '다른 AZ에 Aurora 복제본 생성' 부분
resource "aws_rds_cluster_instance" "second" {


  #checkov:skip=CKV_AWS_118:Enhanced monitoring excluded from lab scope
  #checkov:skip=CKV_AWS_353:Performance Insights excluded from lab scope


  identifier          = "air-orca-db-2"
  cluster_identifier  = aws_rds_cluster.db.id
  engine              = aws_rds_cluster.db.engine
  engine_version      = aws_rds_cluster.db.engine_version
  instance_class      = "db.t4g.medium"
  availability_zone   = var.db_availability_zones[1]
  publicly_accessible = false

  auto_minor_version_upgrade = true # 자동 업데이트


  # 첫 번째 인스턴스가 만들어진 뒤 생성
  depends_on = [aws_rds_cluster_instance.first]
}

# 클러스터 접속 주소 / 장애 시 승격될 경우 대비
output "writer_endpoint" {
  value = aws_rds_cluster.db.endpoint
}

output "reader_endpoint" {
  value = aws_rds_cluster.db.reader_endpoint
}
