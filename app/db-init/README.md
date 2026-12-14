# Aurora 초기화 Lambda

`terraform apply`에서 Aurora 인스턴스 생성 후 `air-orca-db-init`을 호출한다.
프로젝트 루트의 `schema.sql`과 `seed.sql`을 빌드 시 Lambda 패키지에 포함한다.
테이블 7개 생성 → 항공편·좌석 초기 데이터 추가 → 계정 4개에 `grants/*.sql` 적용 순서로 실행한다.
`seed.sql`은 한국 날짜 기준 다음 날부터 30일간 180편·33,120석을 생성한다.
기존 운항편·좌석은 유지하고 누락분만 추가한다. 예약 데이터는 생성하지 않는다.
스키마를 별도로 복제하거나 버전별 마이그레이션 엔진을 추가하지 않는다.

| 계정       | 권한                                                                           |
| ---------- | ------------------------------------------------------------------------------ |
| orca_read  | 항공편·좌석·예약·예약 상세 SELECT                                              |
| orca_write | 예약·예약 상세·비동기 요청 SELECT/INSERT/UPDATE, 이력 SELECT/INSERT            |
| orca_staff | 항공편·좌석·heartbeat SELECT, 예약·예약 상세 SELECT/UPDATE, 이력 SELECT/INSERT |
| orca_repl  | REPLICATION SLAVE, REPLICATION CLIENT ON _._                                   |

write 계정도 항공편·좌석을 조회할 수 있다. 모든 업무 계정에 DELETE·DDL·계정 관리
권한은 부여하지 않는다. 직원 신규 예약 생성과 운항편·좌석 기준정보 수정은 제외한다.
직원별 역할과 고객별 예약 소유권은 WAS/API에서 별도로 검증해야 한다.

## 빌드·배포

온프레미스 연동·binlog·WAS 조회만 시험할 때는 [DB 테스트 구성](../../infra/aws/db-test/README.md)을 사용한다.
`infra/aws/db-test`에서 실행하면 업무 Lambda와 `common-layer.zip`이 필요하지 않다.

Terraform을 실행하는 PC에 Bash, Python 3.12 이상과 pip, curl이 필요하다.
Windows에서는 Git Bash 또는 WSL을 사용하고 `bash`가 PATH에 있어야 한다.
배포 런타임은 Python 3.13이다. `build.sh`를 따로 실행할 필요는 없다.

```bash
terraform -chdir=infra/aws init -backend=false
terraform -chdir=infra/aws plan -out=air-orca.tfplan
# 계획 검토 후 적용
terraform -chdir=infra/aws apply air-orca.tfplan
```

`terraform apply`가 `terraform_data`의 `local-exec`로 `build.sh`를 자동 실행한다.
이 스크립트가 `build/db-init/`에 코드, 의존성, 스키마, 항공편 초기 데이터 SQL, GRANT SQL, AWS 공개 RDS CA
인증서를 준비한 뒤 `archive_file`이 `build/db-init.zip`을 생성한다.
이후 Lambda를 배포하고 Aurora가 준비되면 초기화 함수를 호출한다.
패키지 준비에 실패하면 이후 ZIP 생성과 초기화 배포도 중단한다.

`build/`가 없는 상태에서도 plan할 수 있고 apply에서 폴더와 ZIP을 생성한다.
새 PC나 폴더 삭제 후에도 동작하도록 패키지 준비는 매 apply마다 실행한다.
따라서 plan에는 로컬 빌드 리소스의 교체가 표시된다.
DB 초기화 호출은 소스·계정 시크릿·DB·복제 IP가 바뀔 때만 다시 실행한다.
라이브러리와 버전은 `build.sh`에 직접 지정한다.

Python 실행 파일 이름이 `python`이면 Terraform 실행 환경에 `PYTHON=python`을 설정한다.
현재 저장소에는 Java 백엔드 소스가 없으므로 이 스크립트는 DB 초기화 패키지만 준비한다.
전체 배포에 필요한 기존 업무 Lambda JAR와 공통 레이어는 별도로 준비해야 한다.

`db_replication_host` 기본값은 `172.16.10.100`이다. Aurora에서 보이는 복제 서버의
실제 출발지 IPv4로 설정한다. `orca_repl.sql`의 `%s`는 이 IP를 바인딩하는 Python
드라이버 자리표시자다. CLI에서 수동 적용할 때는 `'172.16.10.100'` 같은 실제 값으로 바꾼다.
기존 DB에 적용할 때 `db_password`는 실제 관리자 암호와 같아야 한다.

## 실행 동작

- 초기화 Lambda는 관리자 시크릿으로 Aurora Writer에 직접 TLS 접속한다.
  업무 계정 read/write/staff만 RDS Proxy에 등록하고 repl은 직접 복제용으로 사용한다.
- 시크릿 값은 로그·환경 변수·호출 결과에 넣지 않는다. 이벤트는
  `{"operation":"initialize"}`만 받는다.
- `GET_LOCK`으로 중복 실행을 차단한다. `CREATE TABLE IF NOT EXISTS`로
  재실행 시 데이터를 보존하지만 기존 테이블의 구조 변경은 수행하지 않는다.
- 계정 암호를 시크릿과 맞추고 기존 직접 권한을 REVOKE한 뒤 GRANT한다.
  운영 중 재실행에는 짧은 권한 공백이 생길 수 있다. 예상 밖 user@host 또는
  상속 역할이 있으면 먼저 실패하므로 이 네 계정에 별도 역할을 추가하지 않는다.
- 초기화 소스·빌드 스크립트·SQL, DB 고유 ID, 시크릿 버전, 복제 IP가 변경되면 재실행한다.
  소스와 설정이 같으면 재빌드만으로 DB 초기화를 재호출하지 않는다.
  destroy에서도 호출하지 않는다. 실패 시 Terraform도 실패한다.
- `seed.sql` 변경도 초기화 재실행을 유발한다. 재실행 시점의 다음 날부터
  30일을 대상으로 누락분을 추가하며, 매일 자동으로 실행되는 일정 작업은 아니다.
- 자동 비밀번호 회전, 스키마 변경 마이그레이션, WAS 장애 전환, 복제 시작은 포함하지 않는다.
  온프레미스 직원 WAS → Proxy의 VPN 경로·SG 허용과 로컬 조회 계정은 별도 구성이다.

실패 원인을 수정한 후 재적용한다. 성공한 호출을 강제로 다시 실행하려면
`terraform -chdir=infra/aws apply -replace=module.db.aws_lambda_invocation.db_init`을 사용한다.

배포 후 관리자 연결에서 `SHOW TABLES FROM airline`과 계정별 `SHOW GRANTS`를 확인한다.

기존 WAF의 `rate_limit = null` 검증식은 Terraform 1.11.4에서 전체 validate를 실패시킨다.
이는 DB 초기화와 별개인 기존 오류로 이번 변경에서는 수정하지 않는다.
