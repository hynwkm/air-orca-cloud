resource "aws_api_gateway_rest_api" "airline" {
  name        = "${var.project_name}-api"
  description = "REST API for airline services"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_request_validator" "parameters" {
  name                        = "${var.project_name}-parameters-validator"
  rest_api_id                 = aws_api_gateway_rest_api.airline.id
  validate_request_body       = false
  validate_request_parameters = true
}

resource "aws_api_gateway_request_validator" "body_and_parameters" {
  name                        = "${var.project_name}-body-and-parameters-validator"
  rest_api_id                 = aws_api_gateway_rest_api.airline.id
  validate_request_body       = true
  validate_request_parameters = true
}


resource "aws_api_gateway_resource" "api" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_rest_api.airline.root_resource_id
  path_part   = "api"
}
