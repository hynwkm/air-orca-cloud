resource "aws_cloudwatch_log_group" "lambda" {
  #checkov:skip=CKV_AWS_158: KMS 암호화는 초기 구현 범위에서 제외
  #checkov:skip=CKV_AWS_338: 개발 프로젝트이므로 로그 보존 기간은 30일로 설정
  for_each          = var.functions
  name              = "/aws/lambda/airline-${replace(each.key, "_", "-")}"
  retention_in_days = 30
}
