data "aws_region" "current" {}

# CloudFront 모듈: API Gateway Origin 도메인 설정에 사용
output "api_gateway_origin_domain" {
  value = "${aws_api_gateway_rest_api.airline.id}.execute-api.${data.aws_region.current.region}.amazonaws.com"
}

# CloudFront 모듈: API Gateway Origin 경로 설정에 사용
output "api_gateway_origin_path" {
  value = aws_api_gateway_stage.airline.stage_name
}
