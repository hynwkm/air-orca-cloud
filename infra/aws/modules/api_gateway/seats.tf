resource "aws_api_gateway_resource" "flight_id" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_resource.flights.id
  path_part   = "{flight_id}"
}

resource "aws_api_gateway_resource" "seats" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_resource.flight_id.id
  path_part   = "seats"
}

resource "aws_api_gateway_method" "get_seat_availability" {
  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.seats.id
  http_method   = "GET"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "get_seat_availability" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.seats.id
  http_method = aws_api_gateway_method.get_seat_availability.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.get_seat_availability_lambda_invoke_arn
}
