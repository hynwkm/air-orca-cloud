resource "aws_api_gateway_resource" "payments" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_rest_api.airline.root_resource_id
  path_part   = "payments"
}

resource "aws_api_gateway_method" "create_payment" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.payments.id
  http_method = "POST"

  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

resource "aws_api_gateway_integration" "create_payment" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.payments.id
  http_method = aws_api_gateway_method.create_payment.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.handle_payment_lambda_invoke_arn
}
