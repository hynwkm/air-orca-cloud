# CloudFront가 S3 요청에 AWS SigV4 서명을 적용하는 OAC
resource "aws_cloudfront_origin_access_control" "s3" {
  name                              = "${var.project_name}-oac"
  description                       = "Private airline frontend"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_response_headers_policy" "security" {
  #checkov:skip=CKV_AWS_259:HSTS preload requires external registration.4

  name = "${var.project_name}-security-headers"

  security_headers_config {
    content_type_options {
      override = true
    }

    frame_options {
      frame_option = "DENY"
      override     = true
    }

    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }

    strict_transport_security {
      access_control_max_age_sec = 31536000
      include_subdomains         = true
      preload                    = false
      override                   = true
    }
  }
}

# 사용자 요청을 S3 또는 API Gateway로 전달하는 CDN 배포
resource "aws_cloudfront_distribution" "edge" {
  #checkov:skip=CKV2_AWS_47: WAF 관리형 Log4j 방어 규칙 및 모듈 연동 별도 검증
  #checkov:skip=CKV_AWS_310: Origin 장애 전환은 프로젝트 범위에서 제외
  #checkov:skip=CKV_AWS_86: CloudFront 접근 로그는 프로젝트 범위에서 제외
  #checkov:skip=CKV_AWS_374: 국가별 접근 제한 미사용

  enabled             = true
  is_ipv6_enabled     = true
  comment             = "${var.project_name} edge"
  default_root_object = "index.html"
  price_class         = "PriceClass_All"
  http_version        = "http2and3"
  wait_for_deployment = false

  aliases    = var.domain_name == "" ? [] : [var.domain_name]
  web_acl_id = var.waf_web_acl_arn

  # S3 정적 웹 파일 원본
  origin {
    domain_name = var.s3_domain
    origin_id   = "frontend-s3"

    # OAC를 통해 CloudFront만 서명된 요청으로 S3에 접근
    origin_access_control_id = aws_cloudfront_origin_access_control.s3.id

    s3_origin_config {
      # OAC 사용 시 기존 OAI는 사용하지 않으므로 빈 값으로 설정
      origin_access_identity = ""
    }
  }

  # API Gateway 원본은 주소가 입력된 경우에만 생성
  dynamic "origin" {
    for_each = var.api_origin_domain == "" ? [] : [var.api_origin_domain]

    content {
      domain_name = origin.value
      origin_id   = "reservation-api"

      # API Gateway의 Stage 경로를 원본 경로에 추가
      origin_path = trimspace(var.api_origin_path) == "" ? "" : "/${trim(trimspace(var.api_origin_path), "/")}"

      custom_origin_config {
        http_port  = 80
        https_port = 443

        # CloudFront와 API Gateway 사이의 통신은 HTTPS만 허용
        origin_protocol_policy = "https-only"
        origin_ssl_protocols   = ["TLSv1.2"]
      }
    }
  }

  # 별도 경로 규칙이 없는 요청은 기본적으로 S3로 전달
  default_cache_behavior {
    target_origin_id       = "frontend-s3"
    viewer_protocol_policy = "redirect-to-https"

    allowed_methods = ["GET", "HEAD"]
    cached_methods  = ["GET", "HEAD"]

    cache_policy_id            = data.aws_cloudfront_cache_policy.static.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.security.id

    compress = true
  }

  # /api/* 요청은 API Gateway로 전달
  dynamic "ordered_cache_behavior" {
    for_each = var.api_origin_domain == "" ? [] : [var.api_origin_domain]

    content {
      path_pattern     = "/api/*"
      target_origin_id = "reservation-api"

      # API 요청도 HTTPS만 허용
      viewer_protocol_policy = "https-only"

      allowed_methods = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      cached_methods  = ["GET", "HEAD"]

      # API 응답은 캐싱하지 않음
      cache_policy_id = data.aws_cloudfront_cache_policy.api.id

      # Host 헤더를 제외한 사용자 요청 정보를 원본에 전달
      origin_request_policy_id = data.aws_cloudfront_origin_request_policy.api.id

      response_headers_policy_id = aws_cloudfront_response_headers_policy.security.id
      compress                   = true
    }
  }

  restrictions {
    geo_restriction {
      # 국가별 접속 제한 없이 모든 지역 허용
      restriction_type = "none"
    }
  }

  viewer_certificate {
    # 사용자 지정 도메인이 없으면 CloudFront 기본 인증서 사용
    cloudfront_default_certificate = var.domain_name == "" ? true : null
    acm_certificate_arn            = var.certificate_arn
    ssl_support_method             = var.domain_name == "" ? null : "sni-only"
    minimum_protocol_version       = var.domain_name == "" ? "TLSv1" : "TLSv1.2_2021"
  }
}
