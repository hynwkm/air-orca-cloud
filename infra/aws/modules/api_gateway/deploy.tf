resource "aws_api_gateway_deployment" "airline" {
  rest_api_id = aws_api_gateway_rest_api.airline.id

  depends_on = [
    aws_api_gateway_integration.search_flights,
    aws_api_gateway_integration.flights_options,
    aws_api_gateway_integration_response.flights_options
  ]

  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_resource.flights.id,
      aws_api_gateway_method.search_flights.id,
      aws_api_gateway_integration.search_flights.id,
      aws_api_gateway_method.flights_options.id,
      aws_api_gateway_integration.flights_options.id,
      aws_api_gateway_method_response.flights_options.id,
      aws_api_gateway_integration_response.flights_options.id
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "airline" {
  rest_api_id   = aws_api_gateway_rest_api.airline.id
  deployment_id = aws_api_gateway_deployment.airline.id
  stage_name    = var.environment
}
