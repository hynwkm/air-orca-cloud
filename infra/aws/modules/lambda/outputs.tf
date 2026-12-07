output "search_flights_lambda_arn" {
  value = aws_lambda_function.search_flights_handler.arn
}

output "search_flights_lambda_name" {
  value = aws_lambda_function.search_flights_handler.function_name
}

output "get_seat_availability_lambda_arn" {
  value = aws_lambda_function.get_seat_availability_handler.arn
}

output "get_seat_availability_lambda_name" {
  value = aws_lambda_function.get_seat_availability_handler.function_name
}

output "create_reservation_producer_arn" {
  value = aws_lambda_function.create_reservation_handler.arn
}

output "create_reservation_producer_name" {
  value = aws_lambda_function.create_reservation_handler.function_name
}

output "process_reservation_consumer_arn" {
  value = aws_lambda_function.process_reservation_worker.arn
}

output "process_reservation_consumer_name" {
  value = aws_lambda_function.process_reservation_worker.function_name
}

output "handle_payment_producer_arn" {
  value = aws_lambda_function.handle_payment_handler.arn
}

output "handle_payment_producer_name" {
  value = aws_lambda_function.handle_payment_handler.function_name
}

output "process_payment_consumer_arn" {
  value = aws_lambda_function.process_payment_worker.arn
}

output "process_payment_consumer_name" {
  value = aws_lambda_function.process_payment_worker.function_name
}
