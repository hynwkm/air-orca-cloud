output "api_gateway_domain" {
  value = "${aws_api_gateway_rest_api.airline.id}.execute-api.${data.aws_region.current.name}.amazonaws.com"
}

output "api_gateway_stage_name" {
  value = aws_api_gateway_stage.airline.stage_name
}
