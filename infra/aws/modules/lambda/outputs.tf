output "search_flights_invoke_arn" {
  value = aws_lambda_function.lambda["search_flights"].invoke_arn
}

output "get_seat_availability_invoke_arn" {
  value = aws_lambda_function.lambda["get_seat_availability"].invoke_arn
}

output "create_reservation_producer_invoke_arn" {
  value = aws_lambda_function.lambda["create_reservation"].invoke_arn
}

output "handle_payment_invoke_arn" {
  value = aws_lambda_function.lambda["handle_payment"].invoke_arn
}

output "process_reservation_consumer_arn" {
  value = aws_lambda_function.lambda["process_reservation"].arn
}

# Cognito Pre Sign-up Lambda ARN
output "pre_sign_up_lambda_arn" {
  value = aws_lambda_function.pre_sign_up.arn
}

output "search_flights_function_name" {
  description = "Search flights Lambda function name"
  value       = aws_lambda_function.lambda["search_flights"].function_name
}

output "get_seat_availability_function_name" {
  description = "Get seat availability Lambda function name"
  value       = aws_lambda_function.lambda["get_seat_availability"].function_name
}

output "create_reservation_producer_function_name" {
  description = "Create reservation Lambda function name"
  value       = aws_lambda_function.lambda["create_reservation"].function_name
}

output "handle_payment_function_name" {
  description = "Handle payment Lambda function name"
  value       = aws_lambda_function.lambda["handle_payment"].function_name
}

output "get_booking_request_invoke_arn" {
  value = aws_lambda_function.lambda["get_booking_request"].invoke_arn
}

output "get_booking_request_function_name" {
  description = "Get booking request Lambda function name"
  value       = aws_lambda_function.lambda["get_booking_request"].function_name
}
