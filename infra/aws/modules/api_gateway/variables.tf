
variable "environment" {
  description = "Deployment environment"
  type        = string
}

variable "aws_cognito_user_pool_user_arn" {
  description = "AWS Cognito User Pool User ARN"
  type        = string
}

# Flight Search Lambda

variable "search_flights_lambda_invoke_arn" {
  description = "Invocation ARN of the flight search Lambda function"
  type        = string
}

# variable "search_flights_lambda_function_name" {
#   description = "Name of the flight search Lambda function"
#   type        = string
# }

# Seat Availability Lambda

variable "get_seat_availability_lambda_invoke_arn" {
  description = "Invocation ARN of the seat availability Lambda function"
  type        = string
}

# variable "get_seat_availability_lambda_function_name" {
#   description = "Name of the seat availability Lambda function"
#   type        = string
# }

# Reservation Lambda

variable "create_reservation_lambda_invoke_arn" {
  description = "Invocation ARN of the reservation creation Lambda function"
  type        = string
}

# variable "create_reservation_lambda_function_name" {
#   description = "Name of the reservation creation Lambda function"
#   type        = string
# }

# Payment Lambda

variable "handle_payment_lambda_invoke_arn" {
  description = "Invocation ARN of the payment handling Lambda function"
  type        = string
}

# variable "handle_payment_lambda_function_name" {
#   description = "Name of the payment handling Lambda function"
#   type        = string
# }
