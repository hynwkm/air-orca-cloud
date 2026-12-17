#trivy:ignore:AWS-0004
resource "aws_api_gateway_method" "flights_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.flights.id
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "flights_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.flights.id
  http_method = aws_api_gateway_method.flights_options.http_method

  type = "MOCK"

  request_templates = {
    "application/json" = "{\"statusCode\": 200}"
  }
}

resource "aws_api_gateway_method_response" "flights_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.flights.id
  http_method = aws_api_gateway_method.flights_options.http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
  }
}

resource "aws_api_gateway_integration_response" "flights_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.flights.id
  http_method = aws_api_gateway_method.flights_options.http_method
  status_code = aws_api_gateway_method_response.flights_options.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
    "method.response.header.Access-Control-Allow-Methods" = "'GET,OPTIONS'"
    "method.response.header.Access-Control-Allow-Origin"  = "'*'"
  }

  depends_on = [
    aws_api_gateway_integration.flights_options
  ]
}


#trivy:ignore:AWS-0004
resource "aws_api_gateway_method" "seats_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.seats.id
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "seats_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.seats.id
  http_method = aws_api_gateway_method.seats_options.http_method

  type = "MOCK"

  request_templates = {
    "application/json" = "{\"statusCode\": 200}"
  }
}

resource "aws_api_gateway_method_response" "seats_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.seats.id
  http_method = aws_api_gateway_method.seats_options.http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
  }
}

resource "aws_api_gateway_integration_response" "seats_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.seats.id
  http_method = aws_api_gateway_method.seats_options.http_method
  status_code = aws_api_gateway_method_response.seats_options.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
    "method.response.header.Access-Control-Allow-Methods" = "'GET,OPTIONS'"
    "method.response.header.Access-Control-Allow-Origin"  = "'*'"
  }

  depends_on = [
    aws_api_gateway_integration.seats_options
  ]
}

#trivy:ignore:AWS-0004
resource "aws_api_gateway_method" "reservations_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.reservations.id
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "reservations_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.reservations.id
  http_method = aws_api_gateway_method.reservations_options.http_method

  type = "MOCK"

  request_templates = {
    "application/json" = "{\"statusCode\": 200}"
  }
}

resource "aws_api_gateway_method_response" "reservations_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.reservations.id
  http_method = aws_api_gateway_method.reservations_options.http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
  }
}

resource "aws_api_gateway_integration_response" "reservations_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.reservations.id
  http_method = aws_api_gateway_method.reservations_options.http_method
  status_code = aws_api_gateway_method_response.reservations_options.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
    "method.response.header.Access-Control-Allow-Methods" = "'POST,OPTIONS'"
    "method.response.header.Access-Control-Allow-Origin"  = "'*'"
  }

  depends_on = [
    aws_api_gateway_integration.reservations_options
  ]
}

#trivy:ignore:AWS-0004
resource "aws_api_gateway_method" "booking_request_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.booking_request_id.id
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "booking_request_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.booking_request_id.id
  http_method = aws_api_gateway_method.booking_request_options.http_method

  type = "MOCK"

  request_templates = {
    "application/json" = "{\"statusCode\": 200}"
  }
}

resource "aws_api_gateway_method_response" "booking_request_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.booking_request_id.id
  http_method = aws_api_gateway_method.booking_request_options.http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
  }
}

resource "aws_api_gateway_integration_response" "booking_request_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.booking_request_id.id
  http_method = aws_api_gateway_method.booking_request_options.http_method
  status_code = aws_api_gateway_method_response.booking_request_options.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
    "method.response.header.Access-Control-Allow-Methods" = "'GET,OPTIONS'"
    "method.response.header.Access-Control-Allow-Origin"  = "'*'"
  }

  depends_on = [
    aws_api_gateway_integration.booking_request_options
  ]
}

#trivy:ignore:AWS-0004
resource "aws_api_gateway_method" "payments_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id   = aws_api_gateway_rest_api.airline.id
  resource_id   = aws_api_gateway_resource.payments.id
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "payments_options" {
  #checkov:skip=CKV2_AWS_53: CORS preflight OPTIONS 요청에는 별도 요청 검증이 필요하지 않음

  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.payments.id
  http_method = aws_api_gateway_method.payments_options.http_method

  type = "MOCK"

  request_templates = {
    "application/json" = "{\"statusCode\": 200}"
  }
}

resource "aws_api_gateway_method_response" "payments_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.payments.id
  http_method = aws_api_gateway_method.payments_options.http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
  }
}

resource "aws_api_gateway_integration_response" "payments_options" {
  rest_api_id = aws_api_gateway_rest_api.airline.id
  resource_id = aws_api_gateway_resource.payments.id
  http_method = aws_api_gateway_method.payments_options.http_method
  status_code = aws_api_gateway_method_response.payments_options.status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
    "method.response.header.Access-Control-Allow-Methods" = "'POST,OPTIONS'"
    "method.response.header.Access-Control-Allow-Origin"  = "'*'"
  }

  depends_on = [
    aws_api_gateway_integration.payments_options
  ]
}
