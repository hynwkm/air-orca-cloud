resource "random_id" "unique_suffix" {
  byte_length = 4
}

module "vpc" {
  source = "./modules/vpc"

  # General
  project_name = var.project_name
  vpc_cidr     = var.vpc_cidr
  # AZ Count
  availability_zone_count = var.availability_zone_count

  # VPC Endpoints
  interface_endpoints = ["sqs", "logs", "secretsmanager", "lambda"]

  # Site-to-Site VPN
  enable_vpn                 = var.enable_vpn
  customer_gateway_public_ip = var.customer_gateway_public_ip
  onprem_replication_cidrs   = var.onprem_replication_cidrs
}

module "sqs" {
  source = "./modules/sqs"

  project_name           = var.project_name
  lambda_timeout_seconds = 60

}

module "s3" {
  source = "./modules/s3"

  bucket_name_prefix = "${var.project_name}-${random_id.unique_suffix.hex}"
  force_destroy      = var.environment != "prod" ? true : false
}

# Aurora와 RDS Proxy는 공통 VPC의 네트워크를 사용한다.
module "db" {
  source = "./modules/db"

  providers = {
    aws = aws
  }

  db_subnet_group_name        = module.vpc.db_subnet_group_name
  private_db_subnet_ids       = module.vpc.private_db_subnet_ids
  db_availability_zones       = module.vpc.db_availability_zones
  aurora_security_group_id    = module.vpc.aurora_security_group_id
  rds_proxy_security_group_id = module.vpc.rds_proxy_security_group_id
  db_password                 = var.db_password
  replication_host            = var.db_replication_host
  db_init_package_path        = "${local.build_dir}/db-init.zip"
  vpc_id                      = module.vpc.vpc_id
  endpoint_security_group_id  = module.vpc.endpoint_security_group_id

  # Include endpoint creation/readiness, not just its security group ID.
  depends_on = [module.vpc]
}

module "waf" {
  source = "./modules/monitoring/modules/waf"

  providers = {
    aws = aws.use1
  }

  project_name = var.project_name

  enforce_rules = false
}

module "acm" {
  count  = var.domain_name != "" ? 1 : 0
  source = "./modules/acm"

  providers = {
    aws = aws.use1
  }

  domain_name = var.domain_name
  zone_id     = data.aws_route53_zone.main[0].zone_id
}

module "lambdas" {
  source = "./modules/lambda"

  project_name = var.project_name

  runtime              = var.lambda_runtime
  common_layer_package = "${local.build_dir}/common-layer.zip"
  # Cognito Pre Sign-up Lambda 배포 패키지
  pre_sign_up_package       = "${local.build_dir}/pre-sign-up.jar"
  private_subnet_ids        = module.vpc.private_subnet_ids
  lambda_security_group_ids = module.vpc.lambda_security_group_ids

  # elasticache_cache_arn = module.elasticache.cache_arn
  # elasticache_user_arn  = module.elasticache.user_arn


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

    get_booking_request = {
      host       = module.db.proxy_reader_endpoint
      database   = module.db.database_name
      secret_arn = module.db.app_secret_arns.read
    }
  }


  reservation_queue_arn = module.sqs.reservation_queue_arn
  reservation_queue_url = module.sqs.reservation_queue_url

  functions = {
    search_flights = {
      handler            = "com.airorca.SearchFlightsHandler::handleRequest"
      deployment_package = "${local.build_dir}/search-flights.jar"
      # reserved_concurrent_executions = 5
      timeout     = 25
      memory_size = 1024
    }

    get_seat_availability = {
      handler            = "com.airorca.GetSeatAvailabilityHandler::handleRequest"
      deployment_package = "${local.build_dir}/get-seat-availability.jar"
      timeout            = 25
      memory_size        = 1024
    }

    create_reservation = {
      handler            = "com.airorca.CreateReservationHandler::handleRequest"
      deployment_package = "${local.build_dir}/create-reservation.jar"
      timeout            = 25
      memory_size        = 512
    }

    process_reservation = {
      handler            = "com.airorca.ProcessReservationHandler::handleRequest"
      deployment_package = "${local.build_dir}/process-reservation.jar"
      timeout            = 60
      memory_size        = 1024
    }

    handle_payment = {
      handler            = "com.airorca.HandlePaymentHandler::handleRequest"
      deployment_package = "${local.build_dir}/handle-payment.jar"
      timeout            = 25
      memory_size        = 1024
    }

    get_booking_request = {
      handler            = "com.airorca.GetBookingRequestHandler::handleRequest"
      deployment_package = "${local.build_dir}/get-booking-request.jar"
      timeout            = 25
      memory_size        = 512
    }
  }
}

module "cognito" {
  source = "./modules/cognito_pool"

  project_name  = var.project_name
  domain_prefix = "${var.project_name}-${random_id.unique_suffix.hex}"

  pre_sign_up_lambda_arn = module.lambdas.pre_sign_up_lambda_arn
  password_policy = var.environment == "prod" ? {
    minimum_length    = 8
    require_lowercase = true
    require_uppercase = false
    require_numbers   = true
    require_symbols   = false
    } : {
    minimum_length    = 6
    require_lowercase = false
    require_uppercase = false
    require_numbers   = false
    require_symbols   = false
  }
}

module "api_gateway" {
  source = "./modules/api_gateway"

  project_name = var.project_name
  environment  = var.environment

  get_seat_availability_lambda_invoke_arn = module.lambdas.get_seat_availability_invoke_arn
  handle_payment_lambda_invoke_arn        = module.lambdas.handle_payment_invoke_arn
  create_reservation_lambda_invoke_arn    = module.lambdas.create_reservation_producer_invoke_arn
  search_flights_lambda_invoke_arn        = module.lambdas.search_flights_invoke_arn
  get_booking_request_lambda_invoke_arn   = module.lambdas.get_booking_request_invoke_arn

  search_flights_function_name        = module.lambdas.search_flights_function_name
  get_seat_availability_function_name = module.lambdas.get_seat_availability_function_name
  create_reservation_function_name    = module.lambdas.create_reservation_producer_function_name
  handle_payment_function_name        = module.lambdas.handle_payment_function_name
  get_booking_request_function_name   = module.lambdas.get_booking_request_function_name

  cognito_user_pool_arn = module.cognito.user_pool_arn
}

module "cloudfront" {
  source = "./modules/cloudfront"

  project_name = var.project_name
  domain_name  = var.domain_name

  s3_domain       = module.s3.regional_domain_name
  certificate_arn = var.domain_name != "" ? module.acm[0].certificate_arn : null

  api_origin_domain = module.api_gateway.api_gateway_origin_domain
  api_origin_path   = module.api_gateway.api_gateway_origin_path

  waf_web_acl_arn = module.waf.web_acl_arn
}

module "route53" {
  count  = var.domain_name != "" ? 1 : 0
  source = "./modules/route53"

  domain_name = var.domain_name
  zone_id     = data.aws_route53_zone.main[0].zone_id

  cloudfront_domain = module.cloudfront.domain_name
  cloudfront_zone   = module.cloudfront.hosted_zone_id
}

module "cognito_client" {
  source = "./modules/cognito_client"

  domain_prefix = "${var.project_name}-${random_id.unique_suffix.hex}"
  user_pool_id  = module.cognito.user_pool_id

  callback_urls = compact([
    var.domain_name != "" ? "https://${var.domain_name}/" : "",
    "https://${module.cloudfront.domain_name}/"
  ])
}

resource "aws_s3_bucket_policy" "cloudfront" {
  bucket = module.s3.bucket_name
  policy = data.aws_iam_policy_document.s3_access.json
}

resource "aws_s3_object" "index" {
  bucket = module.s3.bucket_name
  key    = "index.html"

  source       = "${local.frontend_dir}/index.html"
  source_hash  = filemd5("${local.frontend_dir}/index.html")
  content_type = "text/html; charset=utf-8"

  cache_control = "no-cache, no-store, must-revalidate"
}

resource "aws_s3_object" "css" {
  bucket = module.s3.bucket_name
  key    = "style.css"

  source       = "${local.frontend_dir}/style.css"
  source_hash  = filemd5("${local.frontend_dir}/style.css")
  content_type = "text/css; charset=utf-8"

  cache_control = "no-cache, no-store, must-revalidate"
}

resource "aws_s3_object" "js" {
  bucket = module.s3.bucket_name
  key    = "main.js"

  source       = "${local.frontend_dir}/main.js"
  source_hash  = filemd5("${local.frontend_dir}/main.js")
  content_type = "application/javascript; charset=utf-8"

  cache_control = "no-cache, no-store, must-revalidate"
}

resource "aws_s3_object" "config" {
  bucket = module.s3.bucket_name
  key    = "config.json"

  content      = local.frontend_config
  source_hash  = sha256(local.frontend_config)
  content_type = "application/json; charset=utf-8"

  cache_control = "no-cache, no-store, must-revalidate"
}
