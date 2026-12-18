# Aurora 초기화 Lambda

`terraform apply`에서 Aurora 인스턴스 생성 후 `air-orca-db-init`을 호출한다.
프로젝트 루트의 `schema.sql`과 `seed.sql`을 빌드 시 Lambda 패키지에 포함한다.
테이블 8개 생성 → 항공편·좌석 초기 데이터 추가 → 계정 4개에 `grants/*.sql` 적용 순서로 실행한다.
`seed.sql`은 한국 날짜 기준 다음 날부터 30일간 180편·33,120석을 생성한다.
기존 운항편·좌석은 유지하고 누락분만 추가한다. 예약 데이터는 생성하지 않는다.
스키마를 별도로 복제하거나 버전별 마이그레이션 엔진을 추가하지 않는다.

| 계정         | 권한                                                                                            |
|------------|-----------------------------------------------------------------------------------------------|
| orca_read  | 항공편·좌석·예약·예약 상세 SELECT, seat_hold의 flight_id·seat_no·expires_at SELECT                        |
| orca_write | 예약·예약 상세·비동기 요청 SELECT/INSERT/UPDATE, 이력 SELECT/INSERT, seat_hold SELECT/INSERT/UPDATE/DELETE |
| orca_staff | 항공편·좌석·heartbeat SELECT, 예약·예약 상세 SELECT/UPDATE, 이력 SELECT/INSERT                             |
| orca_repl  | REPLICATION SLAVE, REPLICATION CLIENT ON _._                                                  |

orca_write는 flight를 조회하고 flight_seat을 조회·잠금할 수 있다. 삭제 권한은 seat_hold에만 부여한다.
좌석 조회와 항공편 검색은 만료되지 않은 점유를 판매 가능 좌석에서 제외한다.
예약 워커가 생성하는 점유는 5분간 유효하며 한 요청에 속한 좌석은 같은 만료 시각을 갖는다.
매분 EventBridge가 같은 워커 JAR의 ExpireSeatHoldsHandler를 호출한다. 한 번에 최대 200개 요청을
처리하고, 결제 확정 중인 요청은 건너뛴다. 정리 작업을 기다리지 않고 만료된 좌석을 다시 선택할 수 있다.

## 빌드·배포

프로젝트 루트에서 Terraform 계획을 만들기 전에 패키지를 빌드한다.
Bash, Java 21 JDK, Maven, Python 3.12 이상, pip, curl, zip이 필요하다.
Python 명령이 `python`이면 `PYTHON=python`을 사용한다.

```bash
bash scripts/build.sh
terraform -chdir=infra/aws init -backend=false
terraform -chdir=infra/aws validate
```

SQL과 권한만 변경했을 때는 기존 Java 패키지를 유지하고 `bash scripts/build.sh --db-init-only`로
`build/db-init.zip`을 다시 만들 수 있다. 빌드 결과물에는 스키마, 초기 데이터 SQL, 계정별 권한,
Python 의존성과 RDS 인증서가 포함된다. 배포 시에는 프로젝트의 S3 백엔드를 초기화하고 계획을 검토한다.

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
- 초기화 핸들러·스키마·초기 데이터·권한 SQL, DB 고유 ID, 시크릿 버전, 복제 IP가 변경되면 재실행한다.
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
