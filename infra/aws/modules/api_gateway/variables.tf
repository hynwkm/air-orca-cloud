variable "search_flights_handler_arn" {
  description = "Search flights handler lambda function ARN"
  type        = string
}

variable "search_flights_worker_arn" {
  description = "Search flights worker lambda function ARN"
  type        = string
}

variable "get_seat_availability_handler_arn" {
  description = "Get seat availability handler lambda function ARN"
  type        = string
}

variable "get_seat_availability_worker_arn" {
  description = "Get seat availability worker lambda function ARN"
  type        = string
}

variable "create_reservation_handler_arn" {
  description = "Create reservation handler lambda function ARN"
  type        = string
}

variable "process_reservation_worker_arn" {
  description = "Process reservation worker lambda function ARN"
  type        = string
}

variable "search_flights_handler_name" {
  description = "Search flights handler lambda function name"
  type        = string
}

variable "search_flights_worker_name" {
  description = "Search flights worker lambda function name"
  type        = string
}

variable "get_seat_availability_handler_name" {
  description = "Get seat availabilty handler lambda function name"
  type        = string
}

variable "get_seat_availability_worker_name" {
  description = "Get seat availability worker lambda function name"
  type        = string
}

variable "create_reservation_handler_name" {
  description = "Create reservation handler lambda function name"
  type        = string
}

variable "process_reservation_worker_name" {
  description = "Process reservation worker lambda function name"
  type        = string
}