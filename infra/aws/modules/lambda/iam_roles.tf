# IAM Role for Search Flight Function

resource "aws_iam_role" "search_flights" {
  name = "${var.project_name}-search-flights-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "search_flights" {
  name = "${var.project_name}-search-flights-policy"
  role = aws_iam_role.search_flights.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = var.db_connections["search_flights"].secret_arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "search_flights" {
  role       = aws_iam_role.search_flights.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

# IAM Role for Get Seat Availability Function

resource "aws_iam_role" "get_seat_availability" {
  name = "${var.project_name}-get-seat-availability-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "get_seat_availability" {
  name = "${var.project_name}-get-seat-availability-policy"
  role = aws_iam_role.get_seat_availability.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = var.db_connections["get_seat_availability"].secret_arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "get_seat_availability" {
  role       = aws_iam_role.get_seat_availability.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

# IAM Role for Create Reservation Function

resource "aws_iam_role" "create_reservation" {
  name = "${var.project_name}-create-reservation-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "create_reservation" {
  name = "${var.project_name}-create-reservation-policy"
  role = aws_iam_role.create_reservation.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",

        ]
        Resource = var.reservation_queue_arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "create_reservation" {
  role       = aws_iam_role.create_reservation.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

# IAM Role for Process Reservation Function

resource "aws_iam_role" "process_reservation" {
  name = "${var.project_name}-process-reservation-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "process_reservation" {
  name = "${var.project_name}-process-reservation-policy"
  role = aws_iam_role.process_reservation.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:ChangeMessageVisibility"
        ]
        Resource = var.reservation_queue_arn
      },
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = var.db_connections["process_reservation"].secret_arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "process_reservation" {
  role       = aws_iam_role.process_reservation.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

# IAM Role for Invoke Payment Function

resource "aws_iam_role" "handle_payment" {
  name = "${var.project_name}-handle-payment-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "handle_payment" {
  name = "${var.project_name}-handle-payment-policy"
  role = aws_iam_role.handle_payment.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = var.db_connections["handle_payment"].secret_arn
      },
      {
        Effect   = "Allow"
        Action   = ["sqs:SendMessage"]
        Resource = var.reservation_queue_arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "handle_payment_logs" {
  role       = aws_iam_role.handle_payment.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}


# IAM Role for Get Booking Request Function

resource "aws_iam_role" "get_booking_request" {
  name = "${var.project_name}-get-booking-request-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "get_booking_request" {
  name = "${var.project_name}-get-booking-request-policy"
  role = aws_iam_role.get_booking_request.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = var.db_connections["get_booking_request"].secret_arn
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "get_booking_request" {
  role       = aws_iam_role.get_booking_request.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}


resource "aws_iam_role_policy_attachment" "create_reservation_logs" {
  role       = aws_iam_role.create_reservation.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}
