# Root 설정: 프로젝트 이름
variable "project_name" {
  description = "Project name"
  type        = string
}

# Root 설정: 배포 환경 및 API Gateway Stage 이름
variable "environment" {
  description = "Deployment environment"
  type        = string
}

# Cognito 모듈 출력: API 인증에 사용할 User Pool ARN
variable "cognito_user_pool_arn" {
  description = "AWS Cognito User Pool User ARN"
  type        = string
}

# Lambda 모듈 출력: 항공편 검색 API 통합에 사용
variable "search_flights_lambda_invoke_arn" {
  description = "Invocation ARN of the flight search Lambda function"
  type        = string
}

# Lambda 모듈 출력: 좌석 조회 API 통합에 사용
variable "get_seat_availability_lambda_invoke_arn" {
  description = "Invocation ARN of the seat availability Lambda function"
  type        = string
}

# Lambda 모듈 출력: 예약 생성 API 통합에 사용
variable "create_reservation_lambda_invoke_arn" {
  description = "Invocation ARN of the reservation creation Lambda function"
  type        = string
}

# Lambda 모듈 출력: 결제 처리 API 통합에 사용
variable "handle_payment_lambda_invoke_arn" {
  description = "Invocation ARN of the payment handling Lambda function"
  type        = string
}

variable "search_flights_function_name" {
  description = "The function name of search flights"
  type        = string
}

variable "get_seat_availability_function_name" {
  description = "The function name of get seat availability"
  type        = string
}

variable "create_reservation_function_name" {
  description = "The function name of the create reservation"
  type        = string
}

variable "handle_payment_function_name" {
  description = "The function name of the handle payment"
  type        = string
}

variable "get_booking_request_lambda_invoke_arn" {
  description = "Invocation ARN of the booking request retrieval Lambda function"
  type        = string
}

variable "get_booking_request_function_name" {
  description = "The function name of the get booking request"
  type        = string
}
