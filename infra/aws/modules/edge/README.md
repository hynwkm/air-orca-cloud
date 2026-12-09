# WHALE AIR 항공사 예약 시스템 — Edge 인프라 구축 및 운영 가이드

## 1. 범위

기존 설계에 따라 S3 + CloudFront + OAC + Cognito를 새로 구축하고 로그인용 index.html까지 자동 업로드합니다. 기본 실행에서는 별도 도메인이나 VPC, EC2, NAT Gateway가 필요하지 않습니다.

- S3: 서울 리전, 객체 소유권 BucketOwnerEnforced, 모든 퍼블릭 액세스 차단, SSE-S3, 버전 관리.
- CloudFront: 기본 HTTPS 도메인, HTTP→HTTPS, OAC 요청 서명, 정적 콘텐츠 캐시, 전용 배포 ARN으로 제한된 S3 정책.
- Cognito: 서울 리전, Essentials, 이메일 로그인·자체 회원가입, SPA 앱 클라이언트, 관리형 로그인, Authorization Code + PKCE, 로그인/로그아웃 URL 자동 설정.
- ACM/Route 53: 보유 도메인과 기존 퍼블릭 호스팅 영역 ID를 입력하는 경우에만 생성되는 인증서/DNS 레코드. 인증서는 us-east-1.
- WAF/API Gateway: 팀원 리소스 정보 입력 시 CloudFront 연동만 수행합니다. API Gateway, Lambda, DB 및 WAF 자체는 생성하지 않습니다.
- 테스트 사용자 2명은 직접 회원가입하거나 콘솔에서 생성합니다. 비밀번호를 Terraform 코드/State에 넣지 않습니다.

새 State에서 실행하면 고유 접미사가 붙은 새 리소스가 생성될 수 있습니다. 기존 프로젝트를 수정할 때는 반드시 기존 State와 동일한 작업 폴더를 유지하세요. 팀 공용 리소스는 삭제하지 마세요.

## 2. 폴더 구조

```text
airline-edge-terraform/
├── main.tf                  # Edge 모듈 호출
├── providers.tf             # 서울 + 버지니아 북부
├── versions.tf              # Terraform/AWS/random 버전
├── variables.tf             # 입력 변수 및 검증
├── terraform.tfvars         # 실제 환경별 입력값
├── outputs.tf               # 팀 공유 정보 출력
├── .gitignore
├── README.md
└── modules/edge/
    ├── main.tf              # 모듈 연결, OAC 버킷 정책, HTML 업로드
    ├── variables.tf
    ├── outputs.tf
    ├── versions.tf
    ├── s3/                  # 버킷/보안/버전 관리
    ├── cloudfront/          # CDN/OAC/캐시/API 및 WAF 선택 연결
    ├── cognito/             # User Pool, App Client, Domain, Branding
    ├── acm/                 # 인증서 요청, DNS 검증
    ├── route53/             # A/AAAA Alias
    └── frontend/
        └── index.html.tftpl # 기존 로그인 페이지를 자동 설정용으로 변환
```

각 하위 모듈은 main.tf, variables.tf, outputs.tf, versions.tf를 포함합니다.

의존성: S3 + (선택 ACM) → CloudFront → Cognito(콜백 URL) → S3 HTML 업로드. CloudFront ARN을 사용해 S3 정책을 연결합니다. 도메인이 있다면 CloudFront 이후 Route 53 Alias도 생성합니다. 순환 참조를 피하기 위해 S3 정책과 HTML 업로드는 Edge 상위 모듈에 배치했습니다.

## 3. 실행 순서 (Windows PowerShell / Linux)

수정본은 기존 프로젝트의 동일 경로에 소스 파일을 덮어쓰는 용도입니다. 기존 terraform.tfstate, terraform.tfstate.backup, .terraform 폴더는 보존하세요. 원본 압축과 현재 작업 폴더를 안전하게 백업한 뒤 실행합니다. Terraform 1.9 이상, AWS CLI 인증 정보, 필요한 IAM 권한이 필요합니다. AWS CLI 로그인 방식은 조직에서 지정한 절차를 사용합니다. Access Key/Secret Key를 TF 파일에 넣지 않습니다.

```sh
cd airline-edge-terraform
terraform version
aws sts get-caller-identity
terraform init
terraform fmt -recursive
terraform validate
terraform plan -out=edge.tfplan
terraform apply edge.tfplan
terraform output
```

`get-caller-identity` 결과로 대상 계정을 먼저 확인하고, plan에 예상하지 않은 수정/삭제가 보이면 적용하지 않습니다. `terraform.tfvars` 기본값이면 도메인 관련 리소스는 생성되지 않습니다. IAM 권한에는 S3/CloudFront/Cognito, 선택적으로 ACM/Route 53 및 WAF 연결이 필요합니다. AWS 계정의 SCP/권한 제한에 따라 일부 요청이 거부될 수 있습니다.

## 4. 접속 및 로그인 확인

```sh
terraform output -raw website_url
terraform output -raw cognito_domain
terraform output -raw user_pool_id
terraform output -raw client_id
```

1. website_url을 브라우저에서 열고 항공사 예약 페이지를 확인합니다.
2. 회원가입 버튼 → Cognito 관리형 회원가입 화면으로 이동합니다. 로그인 버튼은 관리형 로그인 화면으로 연결됩니다.
3. 이메일 인증 후 로그인, 웹페이지에서 사용자 이메일과 토큰 발급 상태를 확인합니다.
4. 일반 브라우저와 시크릿 창으로 사용자 A/B를 각각 로그인해 다른 이메일이 표시되는지 확인합니다.
5. 로그아웃 및 다른 계정 로그인 테스트를 합니다.
6. S3 직접 공개 URL은 거부되고 CloudFront에서만 정상 접속되는지 확인합니다.

새 도메인 및 배포 전파가 완료되어야 정상 접속됩니다. HTML 수정 후 `terraform apply` 하면 자동 재업로드됩니다. 오래된 콘텐츠가 보이면 CloudFront 콘솔의 무효화에서 `/*`를 생성합니다. 비용 및 무료 허용량 확인이 필요합니다.

HTML은 Authorization Code + PKCE, state 및 nonce를 사용하고 Cognito JWKS로 ID 토큰 서명과 클레임을 검증합니다. 인증 정보는 sessionStorage에 저장되어 같은 탭에서 새로고침해도 재검증 후 로그인 상태가 유지됩니다. 로그인하면 로그인 자리가 로그아웃으로 바뀌고 회원가입이 숨겨집니다. 로그아웃 또는 토큰 만료 시 초기 상태로 복구됩니다. 검색 및 조회 화면은 입력 조건만 확인하며 실제 예약 API 호출은 아직 구현하지 않았습니다. 운영 환경에서는 검증된 OIDC 라이브러리 및 백엔드 액세스 토큰 검증을 별도로 검토해야 합니다.

## 5. Route 53 + ACM 추가 (선택)

팀 소유 도메인의 DNS가 Route 53의 기존 퍼블릭 호스팅 영역으로 정상 위임된 상태여야 합니다. 별도 도메인 구매나 호스팅 영역 생성은 하지 않습니다.

terraform.tfvars 예시:

```hcl
domain_name    = "airline.example.com"
hosted_zone_id = "Z0123456789EXAMPLE"
```

실제 값으로 변경 후 `terraform plan` 및 `terraform apply` 실행. ACM이 DNS 검증을 완료하면 CloudFront에 인증서를 적용하고 Route 53 A/AAAA Alias를 생성합니다. Cognito 콜백/로그아웃 주소와 HTML 설정도 함께 갱신됩니다. 이미 동일 레코드나 CloudFront 별칭이 존재하면 생성이 실패할 수 있습니다. ACM 검증용 CNAME에만 allow_overwrite = true를 적용했습니다. 기존 CNAME이 본인 프로젝트 소유이며 ACM의 검증값과 일치하는지 먼저 확인하세요. 공유 레코드는 덮어쓰지 마세요. A/AAAA Alias는 기존처럼 자동 덮어쓰지 않습니다. 공유 레코드 충돌은 담당자와 협의한 뒤 별도 서브도메인 또는 import를 검토하세요.

## 6. 팀원 연동 (선택)

```hcl
# 예시이며 실제 값으로 교체
api_origin_domain = "abc123.execute-api.ap-northeast-2.amazonaws.com"
api_origin_path   = ""       # HTTP API $default stage; /prod 등은 stage에 맞춤
waf_web_acl_arn   = ""       # 팀장이 제공한 글로벌 Web ACL ARN
```

CloudFront `/api/*`는 캐시를 비활성화하고, Authorization을 포함한 뷰어 헤더를 Host 제외하고 전달합니다. API Gateway가 실제로 `/api/...` 경로를 받도록 합의해야 합니다. API Gateway 자체는 생성하지 않습니다. HTTP API JWT 권한 부여자의 issuer와 audience는 `terraform output -raw jwt_issuer`, `terraform output -raw client_id`를 팀에 공유합니다. API 보호에 ID 토큰이 아닌 액세스 토큰을 사용하고, 실제 예약 API에 필요한 scope 및 token_use 검증 설계도 함께 협의하세요. 기본 예제는 openid/email scope만 설정합니다. 공개 API 원본 직접 접근에 대한 보호는 백엔드와 별도 설계가 필요합니다.

WAF는 CloudFront 글로벌 범위의 WAFv2 ARN을 입력합니다. 팀장이 관리하는 WAF 자체의 생성 및 삭제는 하지 않습니다.

## 7. 리소스 정리 및 비용

CloudFront는 Terraform AWS 표준 배포(사용량 기반)를 생성합니다. 콘솔의 특정 정액 요금제 가입 상태를 재현하지 않습니다. S3/CloudFront/Cognito 등의 사용량에 따라 비용이 발생할 수 있고, WAF 및 기존 Route 53 호스팅 영역에는 별도 비용이 있을 수 있습니다. 이 코드에는 EC2/RDS/NAT가 없습니다.

삭제 전 반드시 동일 State/계정인지 확인합니다. 이 프로젝트가 생성한 리소스만 대상입니다. 기본값 `force_destroy_bucket = false`는 남은 파일/버전이 있을 경우 S3 삭제를 막습니다. 실습용 버킷에 필요한 데이터가 없음을 확인하고 `force_destroy_bucket = true`로 바꾼 뒤 먼저 `terraform apply`하여 반영합니다. 그 후 아래 명령을 실행합니다.

```sh
terraform plan -destroy -out=edge-destroy.tfplan
terraform apply edge-destroy.tfplan
```

콘솔에서 만든 기존 리소스나 팀 공용 호스팅 영역, 외부 WAF/API Gateway는 이 State에 없으므로 삭제 대상이 아닙니다. State 파일은 민감한 정보가 들어갈 수 있어 Git에 올리지 마세요. 팀 통합 전에는 독립적인 State를 유지하고, 이후 별도로 관리되는 S3 Remote Backend와 잠금(use_lockfile)을 구성하는 것을 권장합니다. 같은 리소스를 여러 State에서 동시에 관리하지 마세요.

## 8. 검증 및 참고 문서

수정본은 기존 소스 및 웹 기능을 유지하면서 ACM CNAME 충돌 설정과 설명 주석을 수정했습니다. 생성 환경에 Terraform CLI 및 AWS 인증 정보가 없으므로 실제 init/validate/plan/apply는 실행하지 못했습니다. 본인 환경에서 검증 후 적용하세요.

- CloudFront: <https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cloudfront_distribution>
- OAC: <https://docs.aws.amazon.com/AmazonCloudFront/latest/DeveloperGuide/private-content-restricting-access-to-s3.html>
- Cognito Managed Login branding: <https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cognito_managed_login_branding>
- Cognito App Client: <https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/cognito_user_pool_client>
- ACM DNS 검증: <https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/acm_certificate_validation>
