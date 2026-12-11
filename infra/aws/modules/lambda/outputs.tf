output "search_flights_lambda_arn" {
  value = aws_lambda_function.lambda["search_flights"].arn
}

output "get_seat_availability_lambda_arn" {
  value = aws_lambda_function.lambda["get_seat_availability"].arn
}

output "create_reservation_producer_arn" {
  value = aws_lambda_function.lambda["create_reservation"].arn
}

output "handle_payment_invoke_arn" {
  value = aws_lambda_function.lambda["handle_payment"].invoke_arn
}

output "process_reservation_consumer_arn" {
  value = aws_lambda_function.lambda["process_reservation"].arn
}
