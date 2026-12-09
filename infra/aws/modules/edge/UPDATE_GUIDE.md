# 수정본 적용 방법 (Windows PowerShell)

## 변경 사항
- ACM 모듈의 검증 CNAME에만 `allow_overwrite = true` 적용.
- 모든 Terraform 소스의 설명 주석 정리 및 HTML/CSS/JavaScript 기능 주석 추가.
- 기존 공식 고래 로고, 로그인/회원가입, 로그인 후 로그아웃 전환, Cognito 연동 변수 유지.
- 기존 Route 53 A/AAAA Alias의 덮어쓰기 방지 설정 유지. VPC 등 신규 리소스는 추가하지 않음.

## 기존 프로젝트에 적용
1. 원본 압축과 현재 사용 중인 프로젝트 폴더를 별도 보관합니다.
2. 수정본 압축을 풀고 `airline-edge-terraform` 내부 파일을 기존 프로젝트의 동일 경로에 덮어씁니다. 작업 중 추가로 변경한 설정값이 있다면 `terraform.tfvars`를 덮어쓰기 전에 비교합니다.
3. 기존 `terraform.tfstate`, `terraform.tfstate.backup`, `.terraform`은 삭제하거나 교체하지 않습니다. 수정본에 포함하지 않은 파일들입니다. `.terraform.lock.hcl`은 업로드한 원본 그대로 포함했습니다.
4. Route 53 콘솔에서 오류가 난 CNAME의 이름/값이 ACM의 DNS 검증 이름/값과 일치하는지, 본인 프로젝트 관리 대상인지 확인합니다. 공유 레코드라면 적용하지 않습니다. Terraform이 레코드를 관리하게 되면 이후 destroy 시 삭제될 수 있습니다.

```powershell
aws sts get-caller-identity
terraform state list
terraform init
terraform fmt -recursive
terraform validate
terraform plan -out=edge.tfplan
```

5. plan에서 의도하지 않은 생성/수정/삭제가 없는지 확인 후 적용합니다.

```powershell
terraform apply edge.tfplan
terraform output
```

원본 압축에 포함된 현재 State에는 ACM 인증서는 있지만 오류가 난 CNAME 리소스는 등록되지 않았습니다. 또한 일부 과거 리소스가 현재 State에 없는 것으로 확인되었습니다. 실제 AWS에 남아 있는지는 조회하지 않았으므로 예상치 못한 리소스 생성이나 이름 충돌이 발생한다면 적용을 중지하고 소유권 및 State를 확인하세요. 기존 State의 내용을 임의로 수정하거나 이전 백업으로 복원하지 않았습니다.

웹 변경이 반영되지 않을 때는 CloudFront 캐시 무효화를 검토합니다.

```powershell
$distributionId = terraform output -raw cloudfront_distribution_id
aws cloudfront create-invalidation --distribution-id $distributionId --paths '/*'
```

실제 AWS 배포 및 Terraform 검증은 현재 환경에서 수행하지 않았습니다. 예약 API는 기존과 동일하게 미연동입니다.
