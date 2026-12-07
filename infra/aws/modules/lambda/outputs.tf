output "search_flights_handler_arn" {
  value = aws_lambda_function.search_flights_handler.arn
}

output "search_flights_worker_arn" {
  value = aws_lambda_function.search_flights_worker.arn
}

output "get_seat_availability_handler_arn" {
  value = aws_lambda_function.get_seat_availability_handler.arn
}

output "get_seat_availability_worker_arn" {
  value = aws_lambda_function.get_seat_availability_worker.arn
}

output "create_reservation_handler_arn" {
  value = aws_lambda_function.create_reservation_handler.arn
}

output "process_reservation_worker_arn" {
  value = aws_lambda_function.process_reservation_worker.arn
}

output "search_flights_handler_name" {
  value = aws_lambda_function.search_flights_handler.arn
}

output "search_flights_worker_name" {
  value = aws_lambda_function.search_flights_worker.arn
}

output "get_seat_availability_handler_name" {
  value = aws_lambda_function.get_seat_availability_handler.arn
}

output "get_seat_availability_worker_name" {
  value = aws_lambda_function.get_seat_availability_worker.arn
}

output "create_reservation_handler_name" {
  value = aws_lambda_function.create_reservation_handler.arn
}

output "process_reservation_worker_name" {
  value = aws_lambda_function.process_reservation_worker.arn
}