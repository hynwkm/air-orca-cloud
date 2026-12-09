output "reservation_queue_arn" {
  value = aws_sqs_queue.db_write_queue.arn

}
