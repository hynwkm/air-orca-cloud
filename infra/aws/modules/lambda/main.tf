# cloudwatch log group

# cloudwatch logs policy

# attach logging policy

#  iam role for lambda execution
resource "aws_iam_role" "search_flights_lambda_role" {
  name = "airline-search-flights-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

resource "aws_iam_role_policy" "search_flights_policy" {
  name = "airline-search-flights-policy"
  role = aws_iam_role.search_flights_lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "elasticache:Connect"
        ]
        Resource = [
          var.elasticache_cache_arn,
          var.elasticache_user_arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "rds-db:connect"
        ]
        Resource = var.rds_proxy_db_user_arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "search_flights_logs" {
  role       = aws_iam_role.search_flights_lambda_role.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}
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

