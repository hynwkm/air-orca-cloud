locals {
  lambda_role_arns = {
    search_flights        = aws_iam_role.search_flights.arn
    get_seat_availability = aws_iam_role.get_seat_availability.arn
    create_reservation    = aws_iam_role.create_reservation.arn
    process_reservation   = aws_iam_role.process_reservation.arn
    handle_payment        = aws_iam_role.handle_payment.arn
  }
}
