module "lambdas" {
  source  = "./modules/lambdas"
  runtime = var.lambda_runtime

  private_subnet_ids        = module.vpc.private_subnet_ids
  lambda_security_group_ids = [module.security_groups.lambda_sg_id]

  elasticache_cache_arn = module.elasticache.cache_arn
  elasticache_user_arn  = module.elasticache.user_arn
  rds_proxy_db_user_arn = module.rds.proxy_db_user_arn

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
    }

    handle_payment = {
      handler            = "com.airorca.HandlePaymentHandler::handleRequest"
      deployment_package = "${path.root}/../../build/handle-payment.jar"
    }
  }
}

module "SQS" {
  source = "./modules/sqs"

}
