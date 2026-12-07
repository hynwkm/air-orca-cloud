resource "aws_api_gateway_rest_api" "airline" {
  name        = "airline-api"
  description = "REST API for airline services"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}
