# WAS 자동 DB 전환

온프레미스 WAS는 `onprem-was-failover`만 사용합니다.
AWS 구축 전후에 같은 WAS 코드를 사용합니다.

| 설정·상태                          | 접속 대상     | 계정           |
|--------------------------------|-----------|--------------|
| Proxy 주소가 없거나 비밀번호 파일이 없음·빈 파일 | 온프레미스 DB  | `web_reader` |
| Proxy 주소와 비밀번호 모두 설정           | RDS Proxy | `orca_staff` |
| AWS 연결 장애·응답 시간 초과             | 온프레미스 DB  | `web_reader` |
| AWS 복구 후 다음 요청                 | RDS Proxy | `orca_staff` |

입력한 비밀번호가 틀리거나 권한·SQL·인증서·파일 접근 권한에 오류가 있으면 그대로 오류를 알립니다.
온프레미스 DB 비밀번호는 항상 필요합니다. AWS Secrets Manager 자동 조회는 하지 않습니다.
직원 웹 로그인은 기존 `kimdaeri` 계정을 사용하며 DB 전환 때문에 로그아웃되지 않습니다.

## 1. 온프레미스를 먼저 실행

`onprem-3tier/start.sh`가 DB → WAS → WEB 순서로 실행합니다.
Rocky의 Docker·RAID(`/srv/mysql-data`) 등 기존 서버 준비 조건은 동일합니다.
`onprem-3tier` 폴더에서 실행합니다.

```bash
sudo bash start.sh
```

이미지가 없으면 자동으로 다운로드·빌드합니다. 소스 변경 후 다시 빌드할 때는 `sudo bash start.sh --prepare`를 사용합니다.
`.env`가 없으면 같은 폴더의 `.env.example`에서 복사합니다.
로그인 해시·세션 키는 같은 폴더의 `.secrets`에 준비하며, 이미 있으면 유지합니다.
최초 설치 시에는 직원 웹 로그인 비밀번호를 입력받고 세션 키를 생성합니다. Proxy 주소·AWS 비밀번호 입력은 요구하지 않습니다.

AWS 구축 전에는 `.env`의 AWS 설정을 다음처럼 둡니다.
기존 `DB_HOST=mysql-replica`, `DB_USER=web_reader` 및 웹 로그인 설정은 유지합니다.

```dotenv
AWS_DB_HOST=
AWS_DB_PASSWORD_FILE=/run/aws-secrets/orca_staff_password.txt
```

AWS 비밀번호 파일은 아직 만들지 않아도 됩니다. 스크립트가 `.secrets` 폴더와 권한을 준비합니다.
이 폴더는 읽기 전용으로 마운트하며, 실행 전 검사 컨테이너와 WAS가 함께 읽을 수 있도록 `:z`로 SELinux 레이블을 지정합니다.
`.env`와 `.secrets`는 Git 및 Docker 빌드 컨텍스트에서 제외됩니다.

Compose 프로젝트명은 `air-orca-onprem-was`, WAS 컨테이너명은 `airorca-was`입니다.
이후 AWS 구축 때문에 WAS 코드를 다시 바꾸거나 이미지를 다시 빌드할 필요는 없습니다. DB·WEB은 그대로 사용합니다.

## 2. AWS 구축 후 실제 값 입력

이 절의 명령은 `onprem-was-failover` 폴더에서 실행합니다.

`.env`에서 `AWS_DB_HOST`를 **RDS Proxy 기본 엔드포인트**로 변경합니다. Aurora 직접 접속 주소가 아닙니다.

```dotenv
AWS_DB_HOST=실제_RDS_Proxy_엔드포인트
AWS_DB_PASSWORD_FILE=/run/aws-secrets/orca_staff_password.txt
```

Secrets Manager에서 확인한 AWS `orca_staff` 비밀번호를 저장합니다. 온프레미스 비밀번호는 변경하지 않습니다.

```bash
sudo install -d -o root -g 10001 -m 750 .secrets
read -rs -p 'AWS orca_staff 비밀번호: ' aws_staff_password
echo
printf '%s\n' "$aws_staff_password" | sudo tee .secrets/orca_staff_password.txt >/dev/null
unset aws_staff_password
sudo chown root:10001 .secrets/orca_staff_password.txt
sudo chmod 640 .secrets/orca_staff_password.txt
sudo docker compose up -d --no-build --force-recreate was
```

`.env` 변경은 실행 중인 컨테이너에 자동 반영되지 않습니다. 위 명령으로 같은 이미지의 컨테이너를 재생성합니다.
`docker compose restart`만으로는 변경된 환경변수가 적용되지 않습니다.
AWS를 새로 구축해 주소나 비밀번호가 달라졌을 때도 같은 절차로 갱신합니다.

Proxy 보안 그룹에는 WAS의 VPN 출발지 `172.16.10.100/32`에서 TCP 3306 접근을 허용해야 합니다.
관련 Terraform 설정은 `infra/aws/modules/vpc/vpn.tf`에 있습니다.
DB 연동 테스트에는 프로젝트 내부의 `infra/aws/db-test` 구성을 사용합니다.
Docker 트래픽의 VPN 라우팅/SNAT도 해당 출발지 주소와 일치해야 합니다.

## 전환 범위와 확인

현재 API는 조회 전용입니다. `orca_staff`의 쓰기 권한을 변경하지 않으며 이 코드가 쓰기 API를 추가하지도 않습니다.
`_read_with_failover`를 쓰기에 사용하면 안 됩니다. 연결 장애 시 예약 정보와 Heartbeat 조회 전체를 온프레미스에서 한 번 재실행합니다.
예약과 Heartbeat는 같은 DB의 같은 읽기 스냅샷을 사용합니다. 복제 설정 자체는 별도로 필요합니다.

AWS 설정이 있으면 매 요청 AWS부터 시도합니다. 연결 제한은 3초, 읽기/쓰기 제한은 각각 5초이며 각 네트워크 작업 기준입니다.
양쪽 DB 연결이 모두 실패하면 기존 API가 503을 반환합니다. 데이터가 없거나 Heartbeat가 오래됐다는 이유로 전환하지 않습니다.

1. 주소가 비어 있는 상태에서 온프레미스 예약 조회 확인.
2. 주소만 입력하고 비밀번호 파일이 없는 상태에서도 온프레미스 조회 확인.
3. 실제 비밀번호 입력 및 컨테이너 재생성 후 Proxy 접속 확인.
4. 테스트 환경에서 Proxy 연결 차단 시 `AWS DB unavailable; retrying read on on-premises` 로그 및 온프레미스 조회 확인.
5. 연결 복구 후 다음 요청에서 AWS 사용 확인. 웹 로그인 세션 유지 확인.

양쪽 데이터가 같을 수 있으므로 DB 접속 기록도 확인합니다. 실제 VPN 연결과 컨테이너 실행은 Rocky에서 검증해야 합니다.
