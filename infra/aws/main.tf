module "lambdas" {
  source = "./modules/lambda"
  runtime = ""
  handler = ""
  elasticache_cache_arn =
  elasticache_user_arn =  
  rds_proxy_db_user_arn =   
  reservation_queue_arn =  SQS.ARN
  private_subnet_ids =  
  lambda_security_group_ids = 
  functions = {
    
  }

}

module "SQS" {
  source = "./modules/sqs"

}
