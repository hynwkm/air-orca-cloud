# Lambda 모듈: event source mapping 설정에 사용
output "reservation_queue_arn" {
  value = aws_sqs_queue.reservation_queue.arn

}
