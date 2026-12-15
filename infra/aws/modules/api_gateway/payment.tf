resource "aws_api_gateway_resource" "payments" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_rest_api.airline.api.id
  path_part   = "payments"
}

resource "aws_api_gateway_model" "payment" {
  rest_api_id  = aws_api_gateway_rest_api.airline.id
  name         = "PaymentRequest"
  content_type = "application/json"

  schema = jsonencode({
    "$schema" = "http://json-schema.org/draft-04/schema#"
    type      = "object"

    required = [
      "request_id",
      "outcome",
      "passengers",
      "legs"
    ]

    properties = {
      request_id = {
        type      = "string"
        minLength = 1
      }

      outcome = {
        type = "string"
        enum = ["APPROVE"]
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
              type = "string"
            }

            family_name = {
              type = "string"
            }

            given_name = {
              type = "string"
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
              type = "integer"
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
                    type = "string"
                  }

                  seat_no = {
                    type = "string"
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

resource "aws_api_gateway_method" "create_payment" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.payments.id
  http_method = "POST"

  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.airline_authorizer.id

  request_validator_id = aws_api_gateway_request_validator.body_and_parameters.id

  request_models = {
    "application/json" = aws_api_gateway_model.payment.name
  }
}

resource "aws_api_gateway_integration" "create_payment" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.payments.id
  http_method = aws_api_gateway_method.create_payment.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.handle_payment_lambda_invoke_arn
}
