resource "aws_api_gateway_resource" "reservations" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_rest_api.airline.root_resource_id
  path_part   = "reserve"
}

resource "aws_api_gateway_method" "create_reservation" {
  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.reservations.id
  http_method   = "POST"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.airline_authorizer.id
}

resource "aws_api_gateway_integration" "create_reservation" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.reservations.id
  http_method = aws_api_gateway_method.create_reservation.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.create_reservation_lambda_invoke_arn
}
