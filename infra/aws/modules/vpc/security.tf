# 서비스별 보안 그룹을 분리하고, 필요한 대상과 포트만 허용한다.
# 인라인 규칙과 별도 규칙을 혼용하지 않는다. 응답 트래픽은 보안 그룹의 상태 추적으로 허용된다.

# 프라이빗 WAS 서브넷에 연결되는 Lambda 함수 전용 보안 그룹.
resource "aws_security_group" "lambda" {
  #checkov:skip=CKV2_AWS_5: Lambda attachment managed by separate Terraform configuration
  name        = "${var.project_name}-lambda-sg"
  description = "Lambda functions in private application subnets"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-lambda-sg"
  }
}

# Lambda의 데이터베이스 연결을 중계하는 RDS Proxy 전용 보안 그룹.
resource "aws_security_group" "rds_proxy" {
  #checkov:skip=CKV2_AWS_5: RDS Proxy attachment managed by separate Terraform configuration
  name        = "${var.project_name}-rds-proxy-sg"
  description = "RDS Proxy for Lambda database connections"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-rds-proxy-sg"
  }
}

# Aurora MySQL Writer와 Reader에 적용할 데이터베이스 보안 그룹.
resource "aws_security_group" "aurora" {
  #checkov:skip=CKV2_AWS_5: Aurora attachment managed by separate Terraform configuration
  name        = "${var.project_name}-aurora-sg"
  description = "Aurora MySQL database cluster"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-aurora-sg"
  }
}

# SQS 및 Secrets Manager 등 인터페이스 VPC Endpoint에 연결할 보안 그룹. Endpoint 자체는 생성하지 않는다.
resource "aws_security_group" "endpoint" {
  name        = "${var.project_name}-endpoint-sg"
  description = "Interface VPC endpoints for Lambda HTTPS calls"
  vpc_id      = aws_vpc.main.id

  tags = {
    Name = "${var.project_name}-endpoint-sg"
  }
}

# Lambda에서 RDS Proxy의 MySQL 포트로만 연결을 허용한다. (송신)
resource "aws_vpc_security_group_egress_rule" "lambda_to_rds_proxy" {
  description                  = "Allow Lambda to access RDS Proxy"
  security_group_id            = aws_security_group.lambda.id
  referenced_security_group_id = aws_security_group.rds_proxy.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

# Lambda에서 RDS Proxy의 MySQL 포트로만 연결을 허용한다. (수신)
resource "aws_vpc_security_group_ingress_rule" "lambda_to_rds_proxy" {
  description                  = "Allow MySQL traffic from Lambda"
  security_group_id            = aws_security_group.rds_proxy.id
  referenced_security_group_id = aws_security_group.lambda.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

# RDS Proxy에서 Aurora MySQL로 연결을 허용한다. (송신)
resource "aws_vpc_security_group_egress_rule" "rds_proxy_to_aurora" {
  description                  = "Allow RDS Proxy to access Aurora"
  security_group_id            = aws_security_group.rds_proxy.id
  referenced_security_group_id = aws_security_group.aurora.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

# RDS Proxy에서 Aurora MySQL로 연결을 허용한다. (수신)
resource "aws_vpc_security_group_ingress_rule" "rds_proxy_to_aurora" {
  description                  = "Allow MySQL traffic from RDS Proxy"
  security_group_id            = aws_security_group.aurora.id
  referenced_security_group_id = aws_security_group.rds_proxy.id
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

# Lambda가 인터페이스 VPC Endpoint를 통해 AWS API를 HTTPS로 호출할 수 있게 한다. (송신)
resource "aws_vpc_security_group_egress_rule" "lambda_to_endpoint" {
  description                  = "Allow Lambda to access VPC Endpoint"
  security_group_id            = aws_security_group.lambda.id
  referenced_security_group_id = aws_security_group.endpoint.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

# Lambda가 인터페이스 VPC Endpoint를 통해 AWS API를 HTTPS로 호출할 수 있게 한다. (수신)
resource "aws_vpc_security_group_ingress_rule" "lambda_to_endpoint" {
  description                  = "Allow HTTPS traffic from Lambda"
  security_group_id            = aws_security_group.endpoint.id
  referenced_security_group_id = aws_security_group.lambda.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}

# 기본 보안 그룹의 모든 통신 차단
resource "aws_default_security_group" "default" {
  vpc_id = aws_vpc.main.id

  ingress = []
  egress  = []

  tags = {
    Name = "${var.project_name}-default-sg"
  }
}
