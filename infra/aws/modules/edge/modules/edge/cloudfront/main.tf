# 콘텐츠 배달 및 OAC / 실제 리소스와 설정
# OAC: CloudFront가 AWS SigV4로 S3 요청을 서명합니다.
# CloudFront가 S3에 보낼 요청에 서명하는 OAC를 만든다.
resource "aws_cloudfront_origin_access_control" "s3" {
  # 상위 모듈에서 받은 공통 이름에 리소스별 접미사를 붙인다.
  name = "${var.name}-oac"
  # 이 설정이나 리소스에 대한 설명.
  description = "Private airline frontend"
  # OAC를 적용할 원본 종류를 S3로 선택한다.
  origin_access_control_origin_type = "s3"
  # CloudFront의 원본 요청에 항상 서명한다.
  signing_behavior = "always"
  # AWS Signature Version 4 방식으로 요청을 서명한다.
  signing_protocol = "sigv4"
}

# AWS가 이미 제공하는 캐시 정책을 조회한다(새 정책 생성 아님).
data "aws_cloudfront_cache_policy" "static" {
  # 정적 웹 파일을 캐싱하는 AWS 관리형 정책 이름.
  name = "Managed-CachingOptimized"
}

# AWS가 이미 제공하는 캐시 정책을 조회한다(새 정책 생성 아님).
data "aws_cloudfront_cache_policy" "api" {
  # API 응답을 캐싱하지 않는 AWS 관리형 정책 이름.
  name = "Managed-CachingDisabled"
}

# AWS 관리형 원본 요청 정책을 조회한다.
data "aws_cloudfront_origin_request_policy" "api" {
  # 사용자 Host 헤더를 제외하고 요청 정보를 전달하는 관리형 정책.
  name = "Managed-AllViewerExceptHostHeader"
}

# AWS 관리형 보안 응답 헤더 정책을 조회한다.
data "aws_cloudfront_response_headers_policy" "security" {
  # 보안 관련 응답 헤더를 추가하는 AWS 관리형 정책.
  name = "Managed-SecurityHeadersPolicy"
}

# 사용자의 웹 요청을 받아 원본에 전달하거나 캐시에서 응답하는 CDN 배포를 만든다.
resource "aws_cloudfront_distribution" "edge" {
  #checkov:skip=CKV2_AWS_47: WAF 관리형 Log4j 방어 규칙 및 모듈 연동 별도 검증
  #checkov:skip=CKV_AWS_310: Origin 장애 전환은 프로젝트 범위에서 제외
  #checkov:skip=CKV_AWS_86: CloudFront 접근 로그는 프로젝트 범위에서 제외
  #checkov:skip=CKV_AWS_374: 국가별 접근 제한 미사용
  # CloudFront 배포를 활성화한다.
  enabled = true
  # IPv6 주소를 통한 접속도 지원한다.
  is_ipv6_enabled = true
  # 콘솔에서 배포를 식별하기 위한 설명.
  comment = "${var.name} edge"
  # 주소 뒤에 파일명이 없으면 index.html을 요청한다.
  default_root_object = "index.html"
  # 모든 CloudFront 엣지 지역을 사용한다. 지역에 따라 전송 비용이 다를 수 있다.
  price_class = "PriceClass_All"
  # 사용자와 HTTP/2 및 HTTP/3 통신을 지원한다.
  http_version = "http2and3"
  # 배포 상태가 완료될 때까지 Terraform이 기다린다.
  wait_for_deployment = true
  # 사용자 지정 도메인이 있으면 대체 도메인으로 등록한다.
  aliases = var.domain_name == "" ? [] : [var.domain_name]
  # WAF ARN이 입력됐을 때만 기존 Web ACL을 연결한다.
  web_acl_id = var.waf_web_acl_arn

  # CloudFront가 콘텐츠를 가져올 원본 서버를 지정한다.
  origin {
    # CloudFront가 접속할 S3 리전별 REST 엔드포인트.
    domain_name = var.s3_domain
    # 원본을 구분하는 내부 식별 이름.
    origin_id = "frontend-s3"
    # S3 원본에 앞에서 생성한 OAC를 연결한다.
    origin_access_control_id = aws_cloudfront_origin_access_control.s3.id
    # S3 REST 원본용 설정. 기존 OAI는 사용하지 않는다.
    s3_origin_config {
      # OAC를 사용하므로 레거시 OAI 값은 비워 둔다.
      origin_access_identity = ""
    }
  }

  # API 원본이 주어질 때만 /api/* 연결 (팀원과 실제 route 경로 합의 필요).
  # API 원본 주소가 입력된 경우에만 API 원본 설정을 생성한다.
  dynamic "origin" {
    # 목록의 원소마다 블록 또는 리소스를 하나씩 생성한다. 빈 목록이면 생성하지 않는다.
    for_each = var.api_origin_domain == "" ? [] : [var.api_origin_domain]
    # dynamic 블록이 실제로 생성하는 설정 내용이다.
    content {
      # 팀원이 제공한 API Gateway 원본 호스트명.
      domain_name = origin.value
      # 원본을 구분하는 내부 식별 이름.
      origin_id = "reservation-api"
      # API 원본에 요청할 때 앞에 붙일 stage 경로.
      origin_path = trimspace(var.api_origin_path) == "" ? "" : "/${trim(trimspace(var.api_origin_path), "/")}"
      # API 같은 HTTP 기반 원본과의 통신 규칙을 정한다.
      custom_origin_config {
        # HTTP 통신 포트 번호.
        http_port = 80
        # HTTPS 통신 포트 번호.
        https_port = 443
        # CloudFront에서 API 원본까지 HTTPS만 사용한다.
        origin_protocol_policy = "https-only"
        # API 원본 통신에 TLS 1.2를 사용한다.
        origin_ssl_protocols = ["TLSv1.2"]
      }
    }
  }

  # 별도 경로 규칙과 일치하지 않는 요청은 기본적으로 S3로 전달한다.
  default_cache_behavior {
    # 이 규칙이 요청을 전달할 원본의 ID.
    target_origin_id = "frontend-s3"
    # 사용자 요청에 HTTPS를 강제한다. redirect는 HTTP를 HTTPS로 전환한다.
    viewer_protocol_policy = "redirect-to-https"
    # 이 경로에서 허용할 HTTP 메서드 목록.
    allowed_methods = ["GET", "HEAD"]
    # 캐시 대상으로 설정할 수 있는 HTTP 메서드 목록.
    cached_methods = ["GET", "HEAD"]
    # 이 경로의 캐싱 방식에 사용할 정책 ID.
    cache_policy_id = data.aws_cloudfront_cache_policy.static.id
    # 응답에 보안 헤더를 추가할 관리형 정책 ID.
    response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
    # 지원하는 파일을 압축하여 전송한다.
    compress = true
  }

  # API 원본이 있을 때만 /api/* 요청 규칙을 추가한다.
  dynamic "ordered_cache_behavior" {
    # 목록의 원소마다 블록 또는 리소스를 하나씩 생성한다. 빈 목록이면 생성하지 않는다.
    for_each = var.api_origin_domain == "" ? [] : [var.api_origin_domain]
    # dynamic 블록이 실제로 생성하는 설정 내용이다.
    content {
      # API 요청과 정적 웹 요청을 구분하는 URL 경로 패턴.
      path_pattern = "/api/*"
      # 이 규칙이 요청을 전달할 원본의 ID.
      target_origin_id = "reservation-api"
      # API 경로는 HTTPS 요청만 허용한다.
      viewer_protocol_policy = "https-only"
      # 이 경로에서 허용할 HTTP 메서드 목록.
      allowed_methods = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      # 캐시 대상으로 설정할 수 있는 HTTP 메서드 목록.
      cached_methods = ["GET", "HEAD"]
      # 이 경로의 캐싱 방식에 사용할 정책 ID.
      cache_policy_id = data.aws_cloudfront_cache_policy.api.id
      # 원본에 전달할 헤더, 쿠키, 쿼리 문자열 정책 ID.
      origin_request_policy_id = data.aws_cloudfront_origin_request_policy.api.id
      # 응답에 보안 헤더를 추가할 관리형 정책 ID.
      response_headers_policy_id = data.aws_cloudfront_response_headers_policy.security.id
      # 지원하는 파일을 압축하여 전송한다.
      compress = true
    }
  }

  # 접속 제한 정책을 지정한다.
  restrictions {
    # 국가별 접속 제한을 설정한다.
    geo_restriction {
      # 국가별 차단 없이 접속을 허용한다.
      restriction_type = "none"
    }
  }

  # 사용자 브라우저와 CloudFront 사이 HTTPS 인증서 설정이다.
  viewer_certificate {
    # 사용자 지정 도메인이 없으면 CloudFront 기본 인증서를 사용한다.
    cloudfront_default_certificate = var.domain_name == "" ? true : null
    # 사용자 지정 도메인에 사용할 ACM 인증서 ARN.
    acm_certificate_arn = var.certificate_arn
    # SNI 방식으로 사용자 지정 TLS 인증서를 제공한다.
    ssl_support_method = var.domain_name == "" ? null : "sni-only"
    # CloudFront 사용자 연결용 TLS 보안 정책. 기본 인증서와 사용자 지정 인증서의 값이 다르다.
    minimum_protocol_version = var.domain_name == "" ? "TLSv1" : "TLSv1.2_2021"
  }
}
