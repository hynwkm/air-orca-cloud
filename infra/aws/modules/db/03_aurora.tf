data "aws_rds_engine_version" "mysql" {
  engine                 = "aurora-mysql"
  parameter_group_family = "aurora-mysql8.0"
  default_only           = false
  latest                 = true
}

# Aurora 클러스터 생성
resource "aws_rds_cluster" "db" {
  cluster_identifier = "air-orca-cluster"
  engine             = "aurora-mysql"
  engine_version     = data.aws_rds_engine_version.mysql.version
  storage_type       = "aurora" # Aurora Standard

  database_name              = "airline"
  master_username            = "orcaadmin"
  master_password_wo         = var.db_password
  master_password_wo_version = 1

  db_subnet_group_name    = aws_db_subnet_group.db.name
  vpc_security_group_ids  = [aws_security_group.db.id]
  backup_retention_period = 7

  final_snapshot_identifier = "air-orca-final"
}

# Writer / 조회와 예약 변경 처리
resource "aws_rds_cluster_instance" "first" {
  identifier          = "air-orca-db-1"
  cluster_identifier  = aws_rds_cluster.db.id
  engine              = aws_rds_cluster.db.engine
  engine_version      = aws_rds_cluster.db.engine_version
  instance_class      = "db.t4g.medium"
  availability_zone   = aws_subnet.a.availability_zone
  publicly_accessible = false
}

# Reader / 읽기와 장애 시 승격
# 콘솔의 '다른 AZ에 Aurora 복제본 생성' 부분
resource "aws_rds_cluster_instance" "second" {
  identifier          = "air-orca-db-2"
  cluster_identifier  = aws_rds_cluster.db.id
  engine              = aws_rds_cluster.db.engine
  engine_version      = aws_rds_cluster.db.engine_version
  instance_class      = "db.t4g.medium"
  availability_zone   = aws_subnet.c.availability_zone
  publicly_accessible = false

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
