resource "aws_api_gateway_resource" "payments" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_rest_api.airline.root_resource_id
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
      "reservation_id",
      "payment_method"
    ]

    properties = {
      reservation_id = {
        type    = "integer"
        minimum = 1
      }

      payment_method = {
        type = "string"
        enum = ["CARD"]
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
