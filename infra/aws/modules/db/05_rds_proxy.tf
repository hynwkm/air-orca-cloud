# Aurora and RDS → 프록시 → 프록시 생성
resource "aws_db_proxy" "orca" {
  name          = "air-orca-proxy"
  engine_family = "MYSQL"
  require_tls   = true # 클라이언트가 암호화된 연결을 사용하도록 TLS 설정

  # subnet, security group 설정
  vpc_subnet_ids         = [aws_subnet.a.id, aws_subnet.c.id] # air-orca-db-a, air-orca-db-c
  vpc_security_group_ids = [aws_security_group.db.id]         # air-orca-db

  role_arn            = aws_iam_role.proxy.arn
  default_auth_scheme = "NONE" # 기본 인증 방식 '없음' 선택 → Secrets Manager 인증 사용

  # orca_read, orca_write 동시 연결
  dynamic "auth" {
    for_each = aws_secretsmanager_secret.app

    content {
      auth_scheme               = "SECRETS"                     # Secrets Manager 사용
      secret_arn                = auth.value.arn                # 보안 암호 선택
      iam_auth                  = "DISABLED"                    # 클라이언트는 MySQL 계정과 암호로 로그인 / IAM 인증 비허용
      client_password_auth_type = "MYSQL_CACHING_SHA2_PASSWORD" # 클라이언트 인증 유형
    }
  }

  # 이후 Proxy 생성
  depends_on = [
    aws_secretsmanager_secret_version.app, # 보안 암호 값 저장 완료
    aws_iam_role_policy.read_secrets       # IAM 조회 권한 설정 완료
  ]
}


# 대상 그룹 구성 → Aurora 클러스터 등록
resource "aws_db_proxy_target" "aurora" {
  db_proxy_name         = aws_db_proxy.orca.name                # RDS Proxy
  target_group_name     = "default"                             # 기본 대상 그룹
  db_cluster_identifier = aws_rds_cluster.db.cluster_identifier # air-orca-cluster

  # second cluster 생성 대기
  depends_on = [aws_rds_cluster_instance.second]
}


# Writer는 기본 RDS Proxy 엔드포인트로 연결된다.
# Reader 읽기 전용 엔드포인트 추가
resource "aws_db_proxy_endpoint" "reader" {
  db_proxy_name          = aws_db_proxy.orca.name
  db_proxy_endpoint_name = "air-orca-proxy-reader"

  target_role            = "READ_ONLY" # Aurora Reader로 연결되는 별도 주소 생성 옵션
  vpc_subnet_ids         = [aws_subnet.a.id, aws_subnet.c.id]
  vpc_security_group_ids = [aws_security_group.db.id]

  depends_on = [aws_db_proxy_target.aurora]
}


# RDS Proxy Writer / 예약 처리 목적
output "proxy_writer_endpoint" {
  value = aws_db_proxy.orca.endpoint
}


# RDS Proxy Reader / 검색 목적
output "proxy_reader_endpoint" {
  value = aws_db_proxy_endpoint.reader.endpoint
}
