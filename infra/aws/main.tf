resource "random_id" "unique_suffix" {
  byte_length = 4
}

locals {
  lambda_timeout_seconds = 30
}

module "vpc" {
  source = "./modules/vpc"

  # General
  project_name = var.project_name
  vpc_cidr     = var.vpc_cidr

  # AZ Count
  availability_zone_count = var.availability_zone_count

  # VPC Endpoints
  interface_endpoints = ["sqs", "logs", "secretsmanager"]

  # Site-to-Site VPN
  enable_vpn                 = var.enable_vpn
  customer_gateway_public_ip = var.customer_gateway_public_ip
  onprem_replication_cidrs   = var.onprem_replication_cidrs
}

module "waf" {
  source = "./modules/monitoring/modules/waf"

  providers = {
    aws = aws.use1
  }

  project_name = var.project_name

  enforce_rules = false
}

// 삭제 예정
module "edge" {
  source = "./modules/edge"

  domain_name    = var.domain_name
  hosted_zone_id = ""

  providers = {
    aws          = aws
    aws.virginia = aws.use1
  }

  project_name = var.project_name

  api_origin_domain = module.api_gateway.api_gateway_domain
  api_origin_path   = module.api_gateway.api_gateway_stage_name

  waf_web_acl_arn = module.waf.web_acl_arn

  force_destroy_bucket = false
}

# module "cloudfront" {
#   source = "./cloudfront"

#   project_name = var.project_name
#   domain_name  = var.domain_name

#   s3_domain       = module.s3.regional_domain_name
#   certificate_arn = local.custom_domain ? module.acm[0].certificate_arn : null

#   api_origin_domain = var.api_origin_domain
#   api_origin_path   = var.api_origin_path

#   waf_web_acl_arn = module.waf.web_acl_arn
# }



# 사용자 지정 도메인이 있을 때만 인증서 발급
module "acm" {
  count  = var.domain_name ? 1 : 0
  source = "./modules/acm"

  providers = {
    aws = aws.virginia
  }

  domain_name = var.domain_name
  zone_id     = module.route53.hosted_zone_id
}

# 웹사이트 주소를 콜백 URL로 전달해 인증 모듈을 호출한다.
module "cognito" {
  source = "./modules/cognito"

  project_name  = var.project_name
  domain_prefix = "${var.project_name}-${random_id.suffix.hex}"
  callback_urls = [
    "https://${module.cloudfront.cloudfront_domain_name}/"
  ]
}

module "api_gateway" {
  source = "./modules/api_gateway"

  project_name = var.project_name
  environment  = var.environment

  get_seat_availability_lambda_invoke_arn = module.lambdas.get_seat_availability_lambda_arn
  handle_payment_lambda_invoke_arn        = module.lambdas.handle_payment_invoke_arn
  create_reservation_lambda_invoke_arn    = module.lambdas.create_reservation_producer_arn
  search_flights_lambda_invoke_arn        = module.lambdas.search_flights_lambda_arn

  cognito_user_pool_arn = module.cognito.user_pool_arn
}

module "lambdas" {
  source = "./modules/lambda"

  project_name = var.project_name
  environment  = var.environment

  runtime              = var.lambda_runtime
  common_layer_package = "${path.root}/../../build/common-layer.zip" #  maybe this should be in tfvar?

  private_subnet_ids        = module.vpc.private_subnet_ids #  this shuld use the module's so it's fine
  lambda_security_group_ids = module.vpc.lambda_security_group_ids

  elasticache_cache_arn = module.elasticache.cache_arn
  elasticache_user_arn  = module.elasticache.user_arn
  rds_proxy_db_user_arn = module.rds.proxy_db_user_arn

  reservation_queue_arn = module.sqs.reservation_queue_arn

  functions = {
    search_flights = { # i think these should just be here, not in tfvar, since it's part of code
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
      timeout            = local.lambda_timeout_seconds
    }

    handle_payment = {
      handler            = "com.airorca.HandlePaymentHandler::handleRequest"
      deployment_package = "${path.root}/../../build/handle-payment.jar"
      timeout            = 30
    }
  }
}

module "sqs" {
  source = "./modules/sqs" # i don't think these actually need anything to exist no real variables.tf

  project_name           = var.project_name
  lambda_timeout_seconds = local.lambda_timeout_seconds

}
