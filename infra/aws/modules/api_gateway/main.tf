resource "aws_api_gateway_rest_api" "airline" {
  name        = "airline-api"
  description = "REST API for airline services"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_request_validator" "parameters" {
  name                        = "airline-parameters-validator"
  rest_api_id                 = aws_api_gateway_rest_api.airline.id
  validate_request_body       = false
  validate_request_parameters = true
}

resource "aws_api_gateway_request_validator" "body_and_parameters" {
  name                        = "airline-body-and-parameters-validator"
  rest_api_id                 = aws_api_gateway_rest_api.airline.id
  validate_request_body       = true
  validate_request_parameters = true
}
