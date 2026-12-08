resource "aws_sqs_queue" "db_write_queue" {
  name                  = "airline-reserve-queue"
  fifo_queue            = true
  deduplication_scope   = "messageGroup"
  fifo_throughput_limit = "perMessageGroupId"

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.db_write_dlq.ARN
    maxReceiveCount     = 4
  })
}

resource "aws_sqs_queue" "db_write_dlq" {
  name = "airline-reserve-dlq"
}

resource "aws_sqs_queue_redrive_allow_policy" "db_write_queue_redrive_allow_policy" {
  queue_url = aws_sqs_queue.db_write_dlq.id
  redrive_allow_policy = jsondecode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.db_write_queue.arn]
  })

}
