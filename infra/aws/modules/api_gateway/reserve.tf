resource "aws_api_gateway_resource" "reservations" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_rest_api.airline.root_resource_id
  path_part   = "reserve"
}

resource "aws_api_gateway_model" "reservation" {
  rest_api_id  = aws_api_gateway_rest_api.airline.id
  name         = "ReservationRequest"
  content_type = "application/json"

  schema = jsonencode({
    "$schema" = "http://json-schema.org/draft-04/schema#"
    type      = "object"

    required = [
      "flight_id",
      "seat_id"
    ]

    properties = {
      flight_id = {
        type    = "integer"
        minimum = 1
      }

      seat_id = {
        type    = "integer"
        minimum = 1
      }
    }

    additionalProperties = false
  })
}

resource "aws_api_gateway_method" "create_reservation" {
  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.reservations.id
  http_method   = "POST"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.airline_authorizer.id

  request_validator_id = aws_api_gateway_request_validator.body_and_parameters.id

  request_models = {
    "application/json" = aws_api_gateway_model.reservation.name
  }
}

resource "aws_api_gateway_integration" "create_reservation" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.reservations.id
  http_method = aws_api_gateway_method.create_reservation.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.create_reservation_lambda_invoke_arn
}
