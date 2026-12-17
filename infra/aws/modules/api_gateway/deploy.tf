
resource "aws_api_gateway_deployment" "airline" {
  rest_api_id = aws_api_gateway_rest_api.airline.id

  depends_on = [
    aws_api_gateway_integration.search_flights,
    aws_api_gateway_integration.get_seat_availability,
    aws_api_gateway_integration.create_reservation,
    aws_api_gateway_integration.get_booking_request,
    aws_api_gateway_integration.handle_payment,

    aws_lambda_permission.search_flights,
    aws_lambda_permission.get_seat_availability,
    aws_lambda_permission.create_reservation,
    aws_lambda_permission.get_booking_request,
    aws_lambda_permission.handle_payment,

    aws_api_gateway_integration.flights_options,
    aws_api_gateway_integration.seats_options,
    aws_api_gateway_integration.reservations_options,
    aws_api_gateway_integration.booking_request_options,
    aws_api_gateway_integration.payments_options,

    aws_api_gateway_integration_response.flights_options,
    aws_api_gateway_integration_response.seats_options,
    aws_api_gateway_integration_response.reservations_options,
    aws_api_gateway_integration_response.booking_request_options,
    aws_api_gateway_integration_response.payments_options
  ]

  triggers = {
    redeployment = sha1(jsonencode([
      # Flight search
      aws_api_gateway_resource.flights,
      aws_api_gateway_method.search_flights,
      aws_api_gateway_integration.search_flights,
      aws_api_gateway_method.flights_options,
      aws_api_gateway_integration.flights_options,
      aws_api_gateway_method_response.flights_options,
      aws_api_gateway_integration_response.flights_options,

      # Seat availability
      aws_api_gateway_resource.seats,
      aws_api_gateway_method.get_seat_availability,
      aws_api_gateway_integration.get_seat_availability,
      aws_api_gateway_method.seats_options,
      aws_api_gateway_integration.seats_options,
      aws_api_gateway_method_response.seats_options,
      aws_api_gateway_integration_response.seats_options,

      # Reservation
      aws_api_gateway_resource.reservations,
      aws_api_gateway_method.create_reservation,
      aws_api_gateway_integration.create_reservation,
      aws_api_gateway_method.reservations_options,
      aws_api_gateway_integration.reservations_options,
      aws_api_gateway_method_response.reservations_options,
      aws_api_gateway_integration_response.reservations_options,

      # Booking request status
      aws_api_gateway_resource.booking_requests,
      aws_api_gateway_resource.booking_request_id,
      aws_api_gateway_method.get_booking_request,
      aws_api_gateway_integration.get_booking_request,
      aws_api_gateway_method.booking_request_options,
      aws_api_gateway_integration.booking_request_options,
      aws_api_gateway_method_response.booking_request_options,
      aws_api_gateway_integration_response.booking_request_options,

      # Payment
      aws_api_gateway_resource.payments,
      aws_api_gateway_method.handle_payment,
      aws_api_gateway_integration.handle_payment,
      aws_api_gateway_method.payments_options,
      aws_api_gateway_integration.payments_options,
      aws_api_gateway_method_response.payments_options,
      aws_api_gateway_integration_response.payments_options
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}


#trivy:ignore:AWS-0003
resource "aws_api_gateway_stage" "airline" {
  #checkov:skip=CKV2_AWS_51: Lambda 프록시 통합을 사용하므로 백엔드 인증용 클라이언트 인증서가 필요하지 않음
  #checkov:skip=CKV2_AWS_29: AWS WAF는 초기 구현 범위에서 제외하고 추후 도입 예정
  #checkov:skip=CKV_AWS_73: X-Ray 추적은 초기 구현 범위에서 제외
  #checkov:skip=CKV_AWS_120: 정적 데이터 캐싱은 ElastiCache에서 처리

  rest_api_id   = aws_api_gateway_rest_api.airline.id
  deployment_id = aws_api_gateway_deployment.airline.id
  stage_name    = var.environment

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_gateway.arn
    format = jsonencode({
      requestId      = "$context.requestId"
      sourceIp       = "$context.identity.sourceIp"
      requestTime    = "$context.requestTime"
      httpMethod     = "$context.httpMethod"
      resourcePath   = "$context.resourcePath"
      status         = "$context.status"
      responseLength = "$context.responseLength"
    })
  }

  depends_on = [aws_api_gateway_account.airline]
}

resource "aws_api_gateway_method_settings" "airline" {
  #checkov:skip=CKV_AWS_225: API Gateway 캐싱 대신 ElastiCache 사용

  rest_api_id = aws_api_gateway_rest_api.airline.id
  stage_name  = aws_api_gateway_stage.airline.stage_name
  method_path = "*/*"

  settings {
    logging_level      = "ERROR"
    metrics_enabled    = true
    data_trace_enabled = false
  }
  depends_on = [aws_api_gateway_account.airline]
}
