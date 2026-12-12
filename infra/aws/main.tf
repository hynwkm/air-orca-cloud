# VPC 모듈 호출
module "vpc" {
  source = "./modules/vpc"

  providers = {
    aws = aws.network
  }

  aws_region   = var.aws_region
  project_name = var.project_name
  vpc_cidr     = var.vpc_cidr

  # DB Subnet Group은 DB 모듈에서 관리한다.
  create_db_subnet_group = false

  # site-to-site VPN 설정
  enable_vpn                 = var.enable_vpn
  customer_gateway_public_ip = var.customer_gateway_public_ip
  onprem_replication_cidrs   = var.onprem_replication_cidrs

  # Secrets Manager 접근 경로 추가
  interface_endpoints = [
  "secretsmanager",
  "sqs"
  ]
}

# Aurora와 RDS Proxy는 공통 VPC의 네트워크를 사용한다.
module "db" {
  source = "./modules/db"

  providers = {
    aws = aws
  }

  private_db_subnet_ids       = module.vpc.private_db_subnet_ids
  db_availability_zones       = module.vpc.network_config.availability_zones
  aurora_security_group_id    = module.vpc.aurora_security_group_id
  rds_proxy_security_group_id = module.vpc.rds_proxy_security_group_id
  db_password                 = var.db_password
}
# 팀장님의 기존 WAF 모듈 호출
module "waf" {
  source = "./modules/monitoring/modules/waf"

  providers = {
    aws = aws.use1
  }

  name          = "air-orca-booking-waf"
  enforce_rules = false
}

# Edge 모듈 호출
module "edge" {
  source         = "./modules/edge"
  domain_name    = var.domain_name
  hosted_zone_id = var.hosted_zone_id
  providers = {
    aws          = aws
    aws.virginia = aws.use1
  }

  aws_region   = var.aws_region
  project_name = var.project_name

  # API Gateway 연동 전까지 비워 둠
  api_origin_domain = module.api_gateway.api_gateway_domain
  api_origin_path   = module.api_gateway.api_gateway_stage_name

  # 기존 WAF 자동 연결
  waf_web_acl_arn = module.waf.web_acl_arn

  # S3 강제 삭제 방지
  force_destroy_bucket = false

  # 기존 Edge의 나머지 필수 변수 추가 필요
}


module "api_gateway" {
  source                                  = "./modules/api_gateway"
  environment                             = var.environment
  get_seat_availability_lambda_invoke_arn = module.lambdas.get_seat_availability_lambda_arn
  handle_payment_lambda_invoke_arn        = module.lambdas.handle_payment_invoke_arn
  create_reservation_lambda_invoke_arn    = module.lambdas.create_reservation_producer_arn
  search_flights_lambda_invoke_arn        = module.lambdas.search_flights_lambda_arn
  aws_cognito_user_pool_user_arn          = module.edge.user_pool_arn

}

module "lambdas" {
  source  = "./modules/lambda"
  runtime = var.lambda_runtime

  environment          = var.environment
  common_layer_package = "${path.root}/../../build/common-layer.zip"

  private_subnet_ids        = module.vpc.private_app_subnet_ids
  lambda_security_group_ids = module.vpc.lambda_security_group_ids

  # elasticache_cache_arn = module.elasticache.cache_arn
  # elasticache_user_arn  = module.elasticache.user_arn
  # rds_proxy_db_user_arn = module.rds.proxy_db_user_arn


  db_connections = {
    search_flights = {
      host       = module.db.proxy_reader_endpoint
      database   = module.db.database_name
      secret_arn = module.db.app_secret_arns.read
    }
  
    get_seat_availability = {
      host       = module.db.proxy_writer_endpoint
      database   = module.db.database_name
      secret_arn = module.db.app_secret_arns.read
    }
  
    process_reservation = {
      host       = module.db.proxy_writer_endpoint
      database   = module.db.database_name
      secret_arn = module.db.app_secret_arns.write
    }
  
    handle_payment = {
      host       = module.db.proxy_writer_endpoint
      database   = module.db.database_name
      secret_arn = module.db.app_secret_arns.write
    }
  }


  reservation_queue_arn = module.sqs.reservation_queue_arn

  functions = {
    search_flights = {
      handler                        = "com.airorca.SearchFlightsHandler::handleRequest"
      deployment_package             = "${path.root}/../../build/search-flights.jar"
      reserved_concurrent_executions = 5
    }

    get_seat_availability = {
      handler            = "com.airorca.GetSeatAvailabilityHandler::handleRequest"
      deployment_package = "${path.root}/../../build/get-seat-availability.jar"
    }

    create_reservation = {
      handler            = "com.airorca.CreateReservationHandler::handleRequest"
      deployment_package = "${path.root}/../../build/create-reservation.jar"
    }

    process_reservation = {
      handler            = "com.airorca.ProcessReservationHandler::handleRequest"
      deployment_package = "${path.root}/../../build/process-reservation.jar"
      timeout            = 30
    }

    handle_payment = {
      handler            = "com.airorca.HandlePaymentHandler::handleRequest"
      deployment_package = "${path.root}/../../build/handle-payment.jar"
      timeout            = 30
    }
  }
}

module "SQS" {
  source = "./modules/sqs"

}
