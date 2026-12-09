resource "aws_api_gateway_resource" "flights" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_rest_api.airline.root_resource_id
  path_part   = "flights"
}

#trivy:ignore:AWS-0004
resource "aws_api_gateway_method" "search_flights" {
  #checkov:skip=CKV_AWS_59: 비로그인 사용자도 이용할 수 있는 공개 API

  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.flights.id
  http_method   = "GET"
  authorization = "NONE"

  request_validator_id = aws_api_gateway_request_validator.parameters.id

  request_parameters = {
    "method.request.querystring.origin_code"      = true
    "method.request.querystring.destination_code" = true
    "method.request.querystring.departure_date"   = true
  }
}

resource "aws_api_gateway_integration" "search_flights" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.flights.id
  http_method = aws_api_gateway_method.search_flights.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.search_flights_lambda_invoke_arn
}

