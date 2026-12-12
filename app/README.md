# Air Orca 웹 프론트엔드

- `index.html`: 페이지 구조와 로고 이미지(기존 내장 이미지 유지)
- `style.css`: 디자인 및 레이아웃
- `main.js`: 로그인, 검색, 좌석 선택, 예약/결제 요청 및 조회 로직
- `config.js`: 로컬 미리보기 전용 설정 (테스트 계정, 실제 API 미호출)

## 로컬 미리보기

저장소 루트에서 `python -m http.server 8000 --directory app`을 실행한 뒤 브라우저에서 `http://localhost:8000/`을 엽니다. 로컬 미리보기는 데모 모드이며 실제 Cognito 인증이나 API 호출을 하지 않습니다.

## AWS 배포

`infra/aws`의 기존 Terraform 작업 폴더와 State를 그대로 사용합니다.

```sh
cd infra/aws
terraform fmt -check -recursive
terraform validate
terraform plan
```

Plan에서 의도하지 않은 리소스 변경이 없는지 확인한 후 적용합니다. Edge 모듈은 `app/index.html`, `app/style.css`, `app/main.js`를 S3 루트에 올리고, 실제 Cognito 설정으로 `config.js`를 별도로 생성합니다. 로컬의 데모 설정은 AWS에 업로드하지 않습니다. 배포 직후 오래된 웹 콘텐츠가 보이면 해당 CloudFront 배포의 `/*` 캐시 무효화를 실행합니다.

기존 `infra/aws/modules/edge/modules/edge/frontend/index.html.tftpl`은 제거했습니다. 기존 프로젝트에 덮어쓸 때 이 파일도 Git에서 삭제합니다. 나머지 모듈 및 State는 변경하지 않습니다. 실제 AWS 배포와 전체 Terraform 검증은 수행하지 않았습니다.
