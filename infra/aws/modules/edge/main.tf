# 루트 모듈: 환경별 설정과 AWS Provider를 Edge 모듈에 전달한다.
# 전체 프로젝트와 통합할 때는 이 모듈 호출을 공통 root로 옮기면 됩니다.
# 전체 엣지 영역을 조립하는 상위 모듈을 호출한다.
module "edge" {
  # 호출할 로컬 Terraform 모듈의 상대 경로.
  source = "./modules/edge"
  # 루트에서 설정한 AWS Provider를 하위 모듈에 전달한다.
  providers = {
    # 기본 AWS Provider(서울)를 그대로 전달한다.
    aws = aws
    # 버지니아 북부 별칭 Provider도 전달한다.
    aws.virginia = aws.virginia
  }

  # AWS 서비스의 기본 리전(서울).
  aws_region = var.aws_region
  # 리소스 이름 앞에 붙일 프로젝트 이름.
  project_name = var.project_name
  # 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
  domain_name = var.domain_name
  # 기존 Route 53 퍼블릭 호스팅 영역의 ID.
  hosted_zone_id = var.hosted_zone_id
  # 팀원이 만든 API Gateway 호스트명(https://와 경로 제외).
  api_origin_domain = var.api_origin_domain
  # API stage 경로. 예: /prod. 기본 stage라면 빈 문자열.
  api_origin_path = var.api_origin_path
  # 팀장이 만든 CloudFront용 WAF Web ACL의 ARN.
  waf_web_acl_arn = var.waf_web_acl_arn
  # S3 삭제 시 내부 파일과 버전까지 삭제할지 결정하는 안전 옵션.
  force_destroy_bucket = var.force_destroy_bucket
}
