resource "aws_iam_role" "expire_seat_holds" {
  name               = "${var.project_name}-expire-seat-holds-role"
  assume_role_policy = aws_iam_role.process_reservation.assume_role_policy
}

resource "aws_iam_role_policy_attachment" "expire_seat_holds" {
  role       = aws_iam_role.expire_seat_holds.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "expire_seat_holds" {
  role = aws_iam_role.expire_seat_holds.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = var.db_connections["expire_seat_holds"].secret_arn
    }]
  })
}

resource "aws_cloudwatch_event_rule" "expire_seat_holds" {
  name                = "${var.project_name}-expire-seat-holds"
  schedule_expression = "rate(1 minute)"
}

resource "aws_lambda_permission" "expire_seat_holds" {
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.lambda["expire_seat_holds"].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.expire_seat_holds.arn
}

resource "aws_cloudwatch_event_target" "expire_seat_holds" {
  rule       = aws_cloudwatch_event_rule.expire_seat_holds.name
  arn        = aws_lambda_function.lambda["expire_seat_holds"].arn
  depends_on = [aws_lambda_permission.expire_seat_holds]
}
