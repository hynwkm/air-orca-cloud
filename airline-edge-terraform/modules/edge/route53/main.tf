# 기존 DNS 영역에 웹 주소 연결 / 실제 리소스와 설정
# 기존 호스팅 영역은 공유 자원이므로 생성하거나 삭제하지 않습니다.
# A/AAAA Alias만 이 프로젝트가 관리합니다.
# 기존 DNS 호스팅 영역에 필요한 레코드를 등록한다.
resource "aws_route53_record" "web" {
  # 기존 DNS 레코드의 중복 생성 오류를 방지한다.
  allow_overwrite = true
  # A(IPv4)와 AAAA(IPv6) 별칭 레코드를 각각 하나씩 만든다.
  for_each = toset(["A", "AAAA"])
  # 이미 존재하는 Route 53 호스팅 영역 ID.
  zone_id = var.zone_id
  # 사용자 지정 웹 도메인을 DNS 레코드 이름으로 사용한다.
  name = var.domain_name
  # 이 설정에서 사용하는 리소스 유형 또는 DNS 레코드 유형.
  type = each.value
  # Route 53에서 CloudFront로 연결하는 AWS 별칭 설정.
  alias {
    # Alias 레코드가 가리킬 CloudFront 배포 도메인.
    name = var.cloudfront_domain
    # CloudFront 대상의 호스팅 영역 ID. 레코드를 생성하는 영역 ID와 구분한다.
    zone_id = var.cloudfront_zone
    # CloudFront 대상 상태 평가를 사용하지 않는다.
    evaluate_target_health = false
  }
}
