# Air Orca Terraform 한글 변수 표기본

이 폴더는 코드에서 값이 들어가는 자리를 찾아보기 위한 학습용 사본이다. 배포할 때는 기존 프로젝트의 Terraform 파일을 사용한다.

| 무엇을 읽을 때              | 표기 예시                                          |
|-----------------------|------------------------------------------------|
| 환경별로 입력하거나 모듈로 전달하는 값 | `"예약 워커 함수명 변수"`                               |
| 고정 문자열 안에 삽입되는 부분     | `"[공통 이름 접두사 변수]-booking-waf"`                 |
| AWS 조회 결과 또는 모듈 출력    | `"현재 AWS 계정 ID 조회값"`, `"조회 Lambda 역할 ARN 출력값"` |

`terraform.tfvars.example`에서 입력 항목을 보고, 루트 `variables.tf`에서 자료형과 검증 조건을 확인한다. 루트 `main.tf`에서 같은 한글 표기를 찾아 어느 모듈로 전달하는지 확인할 수 있다. `bool`, 목록, 객체도 읽기용 코드에서는 따옴표 안에 이름으로 표시한 곳이 있으므로 실제 자료형은 선언을 따른다.

아래는 원본 프로젝트의 설명이다.

# Air Orca 예약 서비스 보안·모니터링

CloudFront용 Web ACL을 생성해 엣지 담당자에게 ARN을 전달한다. 서울 CloudWatch에서 워커와 DLQ를 감시하며, 조회·접수 Lambda의 오류도 함수별로 추가할 수 있다. 온프레미스 Grafana는 기존 IAM 역할로 AWS 지표를 조회한다.

## 배포 구성 선택

Terraform 1.5 이상, hashicorp/aws 5.x 또는 6.x를 사용한다. `name_prefix`는 영문·숫자·하이픈·밑줄 1~52자다. 이 값은 WAF 지표와 IAM 역할 이름에 함께 들어간다.

| 환경              | `env`에 설정할 값                                               | 이 루트의 서비스 IAM 역할 | 서울 CloudWatch 알람                  |
|-----------------|------------------------------------------------------------|-----------------:|-----------------------------------|
| 기존 기본 구성        | 예시의 필수값만 실제 값으로 교체                                         |               0개 | 워커 Errors, DLQ 적체                 |
| IAM을 이 루트에서 관리  | 예시의 `service_iam` 블록 주석 해제                                 |               4개 | 조회·접수·워커 Errors, DLQ 적체           |
| IAM을 다른 파트에서 관리 | `service_iam` 생략, `additional_function_names`에 조회·접수 이름 지정 |               0개 | 지정한 함수별 Errors, 워커 Errors, DLQ 적체 |

현태는 WAF 규칙·모니터링·권한 검토를 담당한다. 승현은 Web ACL을 CloudFront에 연결하고, 현우는 세 Lambda의 실제 이름과 SQS 원본 큐·DLQ를 제공한다. 기훈은 Proxy와 두 DB 계정의 정보를 제공한다. 이 루트에서 서비스 IAM을 켜면 현우·기훈의 서비스 모듈은 출력된 역할 ARN을 받아 사용한다. 같은 역할을 두 상태에서 동시에 생성하거나 관리하면 충돌한다.

## 파일 구성

| 파일                                                | 역할                                                                   |
|---------------------------------------------------|----------------------------------------------------------------------|
| `modules/waf/main.tf`                             | CloudFront용 Web ACL과 AWS 관리형 공통 규칙을 생성한다. `web_acl_arn`을 팀 루트에 반환한다. |
| `modules/observability/iam.tf`                    | 기존 Grafana 역할에 지표·알람 조회 정책 하나를 붙인다. 외부 관리 시 생략한다.                    |
| `modules/observability/monitoring.tf`             | 기본은 워커 오류와 DLQ 적체 알람 2개다. 조회·접수를 추가하면 총 4개다.                         |
| `modules/observability/variables.tf`              | 역할명, 함수명, 큐 이름, 환경별 이름 접두사와 선택적 SNS 토픽 ARN 목록을 받는다.                  |
| `modules/service_iam/lambda.tf`                   | 조회·접수·워커 실행 역할과 함수별 권한을 만든다.                                         |
| `modules/service_iam/proxy.tf`                    | Proxy 역할에 두 DB 계정의 Secret 조회 권한을 부여한다.                               |
| `modules/service_iam/variables.tf` · `outputs.tf` | 서비스 입력값을 검사하고 팀원이 연결할 역할 ARN 4개를 반환한다.                               |

## 팀 Terraform에 연결하기

1. 팀 루트에 세 모듈을 배치하고 이 패키지의 루트 모듈 호출·출력과 입력 선언을 통합한다. `terraform.required_providers`와 버전 제약은 팀 루트의 기존 선언에 병합한다. 팀 루트에 기본 AWS provider 또는 미국 동부 별칭이 이미 있다면 기존 선언을 재사용한다. 배포된 WAF는 기존 모듈 주소와 리소스 이름을 유지한다.
2. 임시 공통 입력은 루트 `variables.tf`의 객체 `env`이다. `terraform.tfvars.example`을 `terraform.tfvars`로 복사한 뒤 예시 역할명·함수명·큐 이름을 실제 값으로 바꾼다. Terraform은 같은 디렉터리의 모든 `.tf`를 함께 읽는다. 팀 통합 시 변수 선언 파일명이 바뀌어도 `var.env` 참조는 유지된다. 변수 구조나 값의 출처가 달라지면 다음과 같이 변경한다.

| 현재 루트 참조                        | 팀 코드 확정 후 연결 예시                                 |
|---------------------------------|-------------------------------------------------|
| `var.env.region`                | 공통 리전 변수가 `aws_region`이면 `var.aws_region`       |
| `var.env.booking_function_name` | 예약 모듈이 함수명을 출력하면 `module.booking.function_name` |
| `var.env.booking_dlq_name`      | 예약 모듈이 큐 이름을 출력하면 `module.booking.dlq_name`     |

3. 승현 담당 CloudFront 배포의 `web_acl_id`에 `module.waf.web_acl_arn`을 전달한다. 배포가 자식 모듈 안에 있으면 팀 루트 → 엣지 모듈 입력 변수 → 배포의 `web_acl_id` 순서로 넘긴다. REST API 예약 요청도 해당 CloudFront 배포를 거칠 때 이 ACL의 검사를 받는다.
4. Grafana 데이터 소스에 CloudWatch를 추가하고 컨테이너에서 기존 역할의 자격 증명을 사용할 수 있게 구성한다. 다른 자격 증명으로 이 역할을 수임하는 환경은 역할 신뢰 정책과 호출 측 수임 권한도 갖춰야 한다. VM에서 AWS CLI 로그인이 되어 있어도 컨테이너의 자격 증명 경로는 따로 확인한다. AWS 키는 Git에 올리지 않는다.
5. 서울에서 Lambda와 SQS 지표를 조회하고, CloudFront용 WAF 지표는 미국 동부 버지니아 북부에서 조회한다. 제공 정책은 기본 지표·알람 패널용이다. Logs Insights나 태그 기반 검색을 추가하면 해당 조회 권한도 검토한다.

## Grafana 정책 소유권

기본값 `manage_grafana_policy = true`는 기존 IAM 역할에 `<name_prefix>-grafana-metrics`라는 인라인 정책을 생성하거나 갱신한다. 역할 생성과 신뢰 정책은 역할 소유자가 맡는다. IAM은 같은 역할·정책 이름으로 쓰면 기존 내용을 갱신하므로, 첫 통합 때 역할 소유자와 아래 예시의 역할명을 교체해 정책 이름을 대조한다. 다른 상태에서 역할의 인라인 정책 전체를 독점 관리하는지도 확인한다.

```bash
aws iam list-role-policies --role-name example-grafana-role
```

외부 관리 환경에서는 `manage_grafana_policy = false`로 두고 역할 소유자가 `modules/observability/iam.tf`의 조회 권한을 제공한다. 이때 `grafana_role_name`은 생략할 수 있다. 이미 이 루트로 배포했다면 false 전환 시 기존 정책 삭제가 계획될 수 있다. 외부로 소유권을 이전할 때는 양쪽 적용을 멈추고 기존 상태에서 해당 정책의 추적을 해제한 뒤 새 소유 상태에 가져온다. 양쪽 plan에서 정책 삭제·덮어쓰기가 없는지 확인한다. 같은 루트에서 기존 설정을 유지하는 업그레이드는 `moved` 블록이 기존 정책과 워커 알람을 새 주소에 연결한다.

## 서비스 IAM 연결

`terraform.tfvars.example`의 `env.service_iam`에 팀 리소스 정보를 채운다. 이 블록을 생략한 기존 환경에서는 서비스 역할을 생성하지 않는다. 배포 후 블록을 제거하면 역할·정책 삭제가 계획되고 조회·접수 알람도 제거될 수 있으므로 서비스가 참조하는 동안 값을 유지한다.

| 팀 루트에서 전달할 값                                   | 서비스 담당자 코드에서 연결할 속성   | 권한                                                   |
|------------------------------------------------|-----------------------|------------------------------------------------------|
| `module.service_iam[0].lookup_lambda_role_arn` | 조회 Lambda의 `role`     | 자체 로그, VPC 연결, 조회 DB 사용자로 Proxy 접속                   |
| `module.service_iam[0].intake_lambda_role_arn` | 접수 Lambda의 `role`     | 자체 로그, 예약 FIFO 큐에 메시지 전송                             |
| `module.service_iam[0].worker_lambda_role_arn` | 워커 Lambda의 `role`     | 자체 로그, 예약 큐 수신·삭제·속성 조회, VPC 연결, 워커 DB 사용자로 Proxy 접속 |
| `module.service_iam[0].rds_proxy_role_arn`     | RDS Proxy의 `role_arn` | 조회·워커 계정의 Secret 두 개 읽기                              |

**같은 팀 루트에서 연결하는 예시** — 기존 예약 모듈 호출 안에 `worker_role_arn = module.service_iam[0].worker_lambda_role_arn`을 넣는다. 예약 모듈에는 `variable "worker_role_arn" { type = string }`을 선언하고 기존 `aws_lambda_function`의 `role`에 `var.worker_role_arn`을 지정한다. DB 모듈도 같은 방식으로 Proxy 역할을 받아 `role_arn`에 지정한다. 독립 상태로 운영 중이면 배포 후 `terraform output -json service_role_arns`로 네 값을 확인한다. IAM을 생략하고 적용한 환경은 같은 명령에서 빈 객체 `{}`를 반환한다.

**권한과 인증 전제**

- 조회·워커는 VPC에서 IAM 토큰과 TLS로 Proxy에 접속하고, Proxy는 Secrets Manager 자격 증명으로 Aurora에 접속한다. DB 담당자는 Proxy에 두 Secret의 인증 항목을 각각 설정한다(`auth_scheme = "SECRETS"`, `iam_auth = "REQUIRED"`, `require_tls = true`). 실제 MySQL 계정명과 Secret의 username을 맞추고 조회 계정에는 SELECT, 워커에는 예약 처리에 필요한 SQL 권한을 부여한다.
- Lambda 이름은 기본 로그 그룹 `/aws/lambda/<함수명>`과 일치시킨다. 기존 알람 입력 `env.booking_function_name`은 워커 이름으로 사용한다. 조회·워커의 VPC 설정 및 Proxy 보안 그룹 연결, 접수 API 호출 권한, SQS 이벤트 소스 매핑과 FIFO DLQ 재처리 설정은 각 서비스 담당 코드에서 연결한다.
- `booking_queue_arn`에는 **원본 예약 FIFO 큐**의 ARN을 넣는다. 기본 예시는 SQS 관리형 암호화와 Secrets Manager 기본 키 기준이다. 고객 관리형 KMS 키를 쓰면 `queue_kms_key_arn` 또는 `secret_kms_key_arns`를 전달하고 키 정책에서도 사용을 허용한다.
- 팀 코드로 통합할 때는 IAM 호출의 개별 입력을 연결한다. 예를 들어 `booking_queue_arn = module.queue.arn`, `proxy_resource_id = split(":", module.db.proxy_arn)[6]`처럼 실제 출력으로 바꾼다. Proxy ID는 ARN 마지막의 `prx-...` 값이다. Proxy 생성에는 **Proxy 역할의 개별 출력**을 직접 사용한다. Lambda 이름은 루트에서 미리 정해 IAM과 함수 모듈 양쪽에 전달한다. 이렇게 하면 첫 배포에서 함수 생성과 역할 생성이 서로를 기다리는 순환 참조를 피할 수 있다.
- 기존 팀 코드가 같은 역할을 생성한다면 Terraform 상태의 소유권과 연결을 먼저 맞춘다. 역할을 Lambda·Proxy에 연결하는 배포 주체에는 대상 역할에 대한 `iam:PassRole` 권한이 필요하다.

[AWS RDS Proxy 인증](https://docs.aws.amazon.com/AmazonRDS/latest/UserGuide/rds-proxy-iam-setup.html) · [Lambda와 SQS](https://docs.aws.amazon.com/lambda/latest/dg/services-sqs-configure.html) · [Lambda VPC 권한](https://docs.aws.amazon.com/lambda/latest/dg/configuration-vpc.html)

## 배포 전 검증과 QA

팀 Terraform 루트에서 실행한다.

```bash
terraform fmt -check -recursive
terraform init
terraform validate
terraform plan
```

| 점검 대상   | 확인 방법                                                                                                                                                                  |
|---------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 변경 계획   | 기본은 Web ACL 1개, Grafana 인라인 정책 1개, 알람 2개다. service_iam 활성 시 서비스 역할 4개와 인라인 정책 4개, 조회·접수 알람 2개가 추가된다. 엣지 담당 상태에서는 CloudFront 연결을 확인한다. 기존 WAF 사용 시 중복 생성이나 교체 계획을 확인한다. |
| 예약 서비스  | CloudFront 주소로 검색·예약·모의 결제를 실행한다. 초기에는 Count 지표와 정상 요청의 오탐을 확인한다. 차단 적용은 검토 후 `env` 객체에 `enforce_waf_rules = true`를 설정한다.                                              |
| Lambda  | 시험 환경에서 함수 실행 오류가 기록된 분에 `AWS/Lambda → Errors` 합계가 1 이상이면 경보로 전환한다. 함수가 정상 반환한 업무상 예약 거절은 별도로 확인한다.                                                                    |
| DLQ     | 시험 메시지가 DLQ에 남은 상태에서 `AWS/SQS → ApproximateNumberOfMessagesVisible`의 1분 최댓값이 1 이상인지 확인한다. 모든 알람은 SNS 토픽을 연결하면 ALARM 전환 시 알림을 요청한다.                                     |
| Grafana | 예약 함수명과 DLQ 이름으로 시간 범위를 지정해 CloudWatch 콘솔과 같은 지표를 조회한다.                                                                                                                |

알람이 OK여도 이름이 틀리면 데이터 누락을 정상으로 처리할 수 있다. 팀 모듈의 실제 함수 이름과 DLQ 이름을 사용하고 시험 요청 뒤 FunctionName·QueueName 차원과 타임스탬프를 대조한다. `Errors`는 Lambda 실행 실패를 센다. 업무상 정상 반환한 예약 거절이나 워커가 부분 배치 응답으로 보고한 개별 메시지 실패는 DLQ와 애플리케이션 기록을 함께 본다.

WAF 기본값은 Count다. 승현이 배포에 연결한 뒤 정상 예약·모의 결제가 통과하는지 확인하고, 차단을 시연할 때 `enforce_waf_rules = true`로 전환한다. 상세 요청 기록이 필요하면 `waf_logging.log_group_arn`에 같은 계정·us-east-1의 기존 `aws-waf-logs-` 로그 그룹 ARN을 지정한다. 로그 그룹의 생성·보관 기간은 그 소유자가 관리한다. 샘플링은 꺼 두며 상세 로그에서는 Authorization, Cookie, 쿼리 문자열을 가린다. Grafana에서 WAF 상세 로그까지 읽으려면 별도의 로그 조회 권한이 필요하다.

서브넷 NACL은 네트워크 담당자와 적용할 서브넷·허용 통신을 결정한 뒤 별도로 관리한다. 온프레미스 웹·DNS 및 Grafana 컨테이너는 VM 구성에서 관리한다.

[Grafana CloudWatch 데이터 소스 설정](https://grafana.com/docs/grafana/latest/datasources/aws-cloudwatch/configure/) · [AWS SQS 지표](https://docs.aws.amazon.com/AWSSimpleQueueService/latest/SQSDeveloperGuide/sqs-available-cloudwatch-metrics.html)

[AWS WAF 지표 이름](https://docs.aws.amazon.com/waf/latest/APIReference/API_VisibilityConfig.html) · [WAF 로그 그룹 요건](https://docs.aws.amazon.com/waf/latest/developerguide/logging-cw-logs.html) · [IAM 인라인 정책 갱신](https://docs.aws.amazon.com/IAM/latest/APIReference/API_PutRolePolicy.html) · [Terraform 상태 주소 이전](https://developer.hashicorp.com/terraform/language/modules/develop/refactoring)
