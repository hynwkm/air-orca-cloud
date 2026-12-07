resource "aws_api_gatewayv2_api" "airline_http_gateway" {
  name          = "airline-http-gateway"
  protocol_type = "HTTP"

}