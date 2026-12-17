resource "aws_api_gateway_resource" "booking_requests" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = "booking-requests"
}

resource "aws_api_gateway_resource" "booking_request_id" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_resource.booking_requests.id
  path_part   = "{request_id}"
}

resource "aws_api_gateway_method" "get_booking_request" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.booking_request_id.id
  http_method = "GET"

  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.airline_authorizer.id

  request_validator_id = aws_api_gateway_request_validator.parameters.id

  request_parameters = {
    "method.request.path.request_id" = true
  }
}

resource "aws_api_gateway_integration" "get_booking_request" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.booking_request_id.id
  http_method = aws_api_gateway_method.get_booking_request.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.get_booking_request_lambda_invoke_arn
}
