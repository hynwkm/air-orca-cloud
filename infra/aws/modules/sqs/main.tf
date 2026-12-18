resource "aws_sqs_queue" "reservation_queue" {
  name                  = "${var.project_name}-reservation-queue.fifo"
  fifo_queue            = true
  deduplication_scope   = "messageGroup"
  fifo_throughput_limit = "perMessageGroupId"

  sqs_managed_sse_enabled = true

  visibility_timeout_seconds = var.lambda_timeout_seconds * 6

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.reservation_dlq.arn
    maxReceiveCount     = 4
  })
}

resource "aws_sqs_queue" "reservation_dlq" {
  name                    = "${var.project_name}-reservation-dlq.fifo"
  fifo_queue              = true
  sqs_managed_sse_enabled = true
}

resource "aws_sqs_queue_redrive_allow_policy" "reservation_dlq_redrive_allow_policy" {
  queue_url = aws_sqs_queue.reservation_dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.reservation_queue.arn]
  })
}
