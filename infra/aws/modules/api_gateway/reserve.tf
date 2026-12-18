resource "aws_api_gateway_resource" "reservations" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = "reservations"
}

resource "aws_api_gateway_model" "reservation" {
  rest_api_id  = aws_api_gateway_rest_api.airline.id
  name         = "ReservationRequest"
  content_type = "application/json"

  schema = jsonencode({
    "$schema" = "http://json-schema.org/draft-04/schema#"
    type      = "object"

    required = [
      "request_id",
      "passengers",
      "legs"
    ]

    properties = {
      request_id = {
        type      = "string"
        minLength = 1
      }

      passengers = {
        type     = "array"
        minItems = 1

        items = {
          type = "object"

          required = [
            "passenger_ref",
            "family_name",
            "given_name"
          ]

          properties = {
            passenger_ref = {
              type    = "integer"
              minimum = 1
              maximum = 65535
            }

            family_name = {
              type      = "string"
              minLength = 1
            }

            given_name = {
              type      = "string"
              minLength = 1
            }
          }

          additionalProperties = false
        }
      }

      legs = {
        type     = "array"
        minItems = 1

        items = {
          type = "object"

          required = [
            "flight_id",
            "assignments"
          ]

          properties = {
            flight_id = {
              type    = "integer"
              minimum = 1
            }

            assignments = {
              type     = "array"
              minItems = 1

              items = {
                type = "object"

                required = [
                  "passenger_ref",
                  "seat_no"
                ]

                properties = {
                  passenger_ref = {
                    type    = "integer"
                    minimum = 1
                    maximum = 65535
                  }

                  seat_no = {
                    type      = "string"
                    minLength = 1
                  }
                }

                additionalProperties = false
              }
            }
          }

          additionalProperties = false
        }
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
