resource "aws_api_gateway_resource" "flights" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_rest_api.airline.root_resource_id
  path_part   = "flights"
}

resource "aws_api_gateway_method" "search_flights" {
  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.flights.id
  http_method   = "GET"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "search_flights" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.flights.id
  http_method = aws_api_gateway_method.search_flights.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.search_flights_lambda_invoke_arn
}
