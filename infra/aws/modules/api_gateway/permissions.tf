# Allow API Gateway to invoke search_flights
resource "aws_lambda_permission" "search_flights" {
  statement_id  = "AllowAPIGatewayInvokeSearchFlights"
  action        = "lambda:InvokeFunction"
  function_name = var.search_flights_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.airline.execution_arn}/*/*"
}

# Allow API Gateway to invoke get_seat_availability
resource "aws_lambda_permission" "get_seat_availability" {
  statement_id  = "AllowAPIGatewayInvokeSeatAvailability"
  action        = "lambda:InvokeFunction"
  function_name = var.get_seat_availability_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.airline.execution_arn}/*/*"
}

# Allow API Gateway to invoke create_reservation
resource "aws_lambda_permission" "create_reservation" {
  statement_id  = "AllowAPIGatewayInvokeCreateReservation"
  action        = "lambda:InvokeFunction"
  function_name = var.create_reservation_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.airline.execution_arn}/*/*"
}

# Allow API Gateway to invoke handle_payment
resource "aws_lambda_permission" "handle_payment" {
  statement_id  = "AllowAPIGatewayInvokeHandlePayment"
  action        = "lambda:InvokeFunction"
  function_name = var.handle_payment_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.airline.execution_arn}/*/*"
}


resource "aws_lambda_permission" "get_booking_request" {
  statement_id  = "AllowAPIGatewayInvokeGetBookingRequest"
  action        = "lambda:InvokeFunction"
  function_name = var.get_booking_request_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.airline.execution_arn}/*/*"
}
