# API Gateway 모듈: Lambda 통합에 사용
output "search_flights_lambda_arn" {
  value = aws_lambda_function.search_flights_handler.arn
}

output "get_seat_availability_lambda_arn" {
  value = aws_lambda_function.get_seat_availability_handler.arn
}

output "create_reservation_producer_arn" {
  value = aws_lambda_function.create_reservation_handler.arn
}

output "handle_payment_invoke_arn" {
  value = aws_lambda_function.handle_payment_handler.invoke_arn
}

# SQS 모듈: 연동 설정에 사용
output "process_reservation_consumer_arn" {
  value = aws_lambda_function.process_reservation_worker.arn
}

