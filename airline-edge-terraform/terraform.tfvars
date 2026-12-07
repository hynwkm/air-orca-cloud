# 환경별 설정값: 리전, 도메인, 팀원 연동 정보 등을 지정한다.
# AWS 서비스의 기본 리전(서울).
aws_region = "ap-northeast-2"
# 리소스 이름 앞에 붙일 프로젝트 이름.
project_name = "airline-edge"

# 기본 실습: 도메인 없이 CloudFront HTTPS 주소 사용.
# 보유 도메인과 기존 퍼블릭 호스팅 영역 ID를 동시에 넣으면 ACM/DNS 연동.
# 사용자가 접속할 웹 도메인. 빈 문자열이면 CloudFront 기본 주소 사용.
domain_name = ""
# 기존 Route 53 퍼블릭 호스팅 영역의 ID.
hosted_zone_id = ""

# 팀원 연동 전에는 비워 둡니다.
# 팀원이 만든 API Gateway 호스트명(https://와 경로 제외).
api_origin_domain = ""
# API stage 경로. 예: /prod. 기본 stage라면 빈 문자열.
api_origin_path = ""
# 팀장님이 만든 CloudFront용 WAF Web ACL의 ARN.
waf_web_acl_arn = ""

# 안전 기본값: 버킷에 파일/버전이 남아 있으면 destroy가 중단됩니다.
# 실습 버킷인지 확인한 뒤 true로 바꾸면 객체/버전까지 정리할 수 있습니다.
# S3 삭제 시 내부 파일과 버전까지 삭제할지 결정하는 안전 옵션.
force_destroy_bucket = false
