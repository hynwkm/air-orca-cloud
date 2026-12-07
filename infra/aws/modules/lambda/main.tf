# cloudwatch log group

# cloudwatch logs policy

# attach logging policy

# package the lambda function code

data "archive_file" "search_flights_package" {
  type        = "zip"
  source_file = "index.js"
  output_path = "index.zip"
}

# lambda function

resource "aws_lambda_function" "search_flights_lambda" {
  filename         = "index.zip"
  function_name    = "search_flights_func"
  role             = aws_iam_role.search_flights_lambda_role.arn
  handler          = var.handler
  runtime          = var.runtime
  source_code_hash = data.archive_file.search_flights_package.output_base64sha256
}

# logging configs

# error handling for retries

# container image function

# common dependencies layer

# function usingthe layer

