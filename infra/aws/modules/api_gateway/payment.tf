resource "aws_api_gateway_resource" "payments" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_resource.api.id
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
      "confirmation_token",
      "outcome"
    ]

    properties = {
      request_id = {
        type      = "string"
        minLength = 1
      }

      confirmation_token = {
        type      = "string"
        minLength = 1
      }

      outcome = {
        type = "string"
        enum = ["APPROVE", "DECLINE", "CANCEL"]
      }
    }

    additionalProperties = false
  })
}

resource "aws_api_gateway_method" "handle_payment" {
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

resource "aws_api_gateway_integration" "handle_payment" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.payments.id
  http_method = aws_api_gateway_method.handle_payment.http_method

  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.handle_payment_lambda_invoke_arn
}


resource "aws_api_gateway_resource" "payment_result" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  parent_id   = aws_api_gateway_resource.payments.id
  path_part   = "result"
}


resource "aws_api_gateway_model" "payment_result" {
  rest_api_id  = aws_api_gateway_rest_api.airline.id
  name         = "PaymentResultRequest"
  content_type = "application/json"

  schema = jsonencode({
    "$schema" = "http://json-schema.org/draft-04/schema#"
    type      = "object"
    required  = ["confirmation_token"]
    properties = {
      confirmation_token = {
        type    = "string"
        pattern = "^[A-Za-z0-9_-]{43}$"
      }
    }
    additionalProperties = false
  })
}

resource "aws_api_gateway_method" "payment_result" {
  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.payment_result.id
  http_method   = "POST"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.airline_authorizer.id

  request_validator_id = aws_api_gateway_request_validator.body_and_parameters.id
  request_models = {
    "application/json" = aws_api_gateway_model.payment_result.name
  }
}

resource "aws_api_gateway_integration" "payment_result" {
  rest_api_id             = aws_api_gateway_rest_api.airline.id
  resource_id             = aws_api_gateway_resource.payment_result.id
  http_method             = aws_api_gateway_method.payment_result.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = var.handle_payment_lambda_invoke_arn
}
