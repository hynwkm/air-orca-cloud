resource "aws_cloudwatch_log_group" "lambda" {

  for_each          = var.functions
  name              = "/aws/lambda/airline-${replace(each.key, "_", "-")}"
  retention_in_days = 30
}
