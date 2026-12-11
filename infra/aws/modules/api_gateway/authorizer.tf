resource "aws_api_gateway_authorizer" "airline_authorizer" {
  name          = "${var.project_name} API Gateway authorizer"
  rest_api_id   = aws_api_gateway_rest_api.airline.id
  type          = "COGNITO_USER_POOLS"
  provider_arns = [var.cognito_user_pool_arn]

}
