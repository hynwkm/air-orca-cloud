# 예약 Lambda 3개와 Common Layer·Worker 연동 검토안

공유해 주신 9개 항목을 검토했습니다. 기존 Lambda 5개, FIFO, RDS Proxy, 테이블 7개를 유지하는 방향에 동의합니다. 아래 제안까지 함께 확인해 주시면 해당 규격으로 구현하겠습니다. 제안은 팀 합의 전이며 현재 배포 상태를 나타내지 않습니다.

## 1. 그대로 적용 가능한 항목

- JsonUtils.toJson(Object), fromJson(String, Class<T>), AuthUtils.getCognitoSub(event), AuthenticationException, ApiResponse.success/error와 ReservationRequest 중첩 record 구성을 사용합니다. 인증 예외는 401, 잘못된 요청 JSON은 400, 내부 응답 역직렬화 실패는 외부 입력 오류와 구분합니다.
- POST /payments는 request_id, outcome, passengers, legs를 받습니다. 신규 DECLINE과 CANCEL은 각각 HTTP 200 DECLINED와 CANCELLED로 반환하고 저장하거나 전송하지 않습니다. APPROVE는 PENDING 커밋 후 DB 연결을 닫고 Create Reservation을 동기 호출합니다.
- Create Reservation은 Authorizer 없이 내부 요청만 처리합니다. 요청과 일치하는 request_id, ACCEPTED, 비어 있지 않은 message_id가 확인되어야 202 PENDING과 confirmation_token을 반환합니다. 호출 오류, FunctionError, 응답 유실, QUEUE_SEND_FAILED는 503이며 DB는 PENDING을 유지합니다.
- POST /payments/result는 인증된 sub와 토큰 해시로 조회합니다. 일치하지 않으면 404, 일치하면 200과 현재 상태를 반환합니다. 화면은 2초 간격으로 최대 15회 조회하며 시간 초과 시 같은 요청을 유지합니다. 재접수 시 직접 반환되는 200 최종 결과도 처리합니다.
- GET /flights/{flight_id}/seats는 기존 seats 배열과 code, status를 유지하고 cabin_class, fare_krw를 사용합니다. status는 AVAILABLE, BOOKED, BLOCKED입니다. sale_status는 내부 판매 상태입니다. 좌석이 없으면 기존처럼 빈 배열을 반환하는 안입니다.

## 2. Common Layer 담당자에게 요청드리는 내용

1. 해시 생성 전 DTO 생성 방법을 확정해 주세요. 생성자가 requestHash의 null을 거부하면 최초 해시를 계산할 수 없습니다. 공통 팩터리 ReservationRequest.create(int schemaVersion, String requestId, String cognitoSub, List<Passenger> passengers, List<Leg> legs)를 제안합니다. 정규화와 검증 후 generateHashHex를 적용한 완성 객체를 반환하고, 수신 측에서는 전달된 해시를 덮어쓰지 않고 검증해야 합니다. 기존 생성자로 같은 처리가 가능하면 별도 메서드는 필요 없습니다.
2. 해시에 사용한 이름과 좌석 값이 SQS 본문과 DB에도 동일하게 반영되어야 합니다. 이름 NFC 및 양끝 공백 제거, 좌석 양끝 공백 제거 및 영문 대문자 변환 후 길이와 중복을 검사해 주세요. 승객과 배정은 passenger_ref 순으로 정렬하고 구간 순서는 유지합니다. 한국어 분해형 이름, 소문자 좌석, 왕복 구간을 포함한 공통 테스트 입력과 기대 SHA-256 HEX 한 건을 공유해 주세요.
3. passenger_ref는 실제 reservation_item의 SMALLINT UNSIGNED에 맞춰 1~65535로 제한하고 한 예약의 승객 수는 1~5명으로 유지하는 안입니다. 구간은 1~2개이며 동일 항공편 중복 없이 구간마다 전원에게 한 좌석씩 배정합니다. flight_id는 양의 long, 화면에서는 안전 정수만 허용합니다. 누락, null, 소수의 정수 변환, 미지원 schema_version, 잘못된 64자리 소문자 HEX는 거부합니다. 검증 오류와 verifyHash 불일치 시 반환값 또는 예외 타입을 명시해 주세요.
4. DatabaseConnection.getConnection()이 호출별로 닫을 수 있는 JDBC Connection을 제공하고, setAutoCommit(false), commit, rollback과 SQLException 처리가 가능한지 확인해 주세요. DB_HOST, DB_PORT, DB_NAME, DB_SECRET_ARN을 쓰고 세션 시간은 UTC로 맞춥니다. 현재 Terraform은 좌석 조회에 Writer와 읽기 계정, 결제에 Writer와 쓰기 계정을 전달합니다. 별도 getReadConnection()은 필요하지 않습니다.
5. common-layer 1.0.0에 SDK BOM 2.41.0의 lambda, sqs, secretsmanager와 동기 HTTP 구현체가 배포 ZIP에 포함되는지 확인해 주세요. Java 21 빌드에서 Lambda 모듈은 제공된 라이브러리를 provided로 참조합니다. 로컬 Maven 설치 방법과 실제 common.jar, build/common-layer.zip 경로도 공유해 주세요.
6. Lambda 런타임의 기본 JSON 변환에 의존하지 않도록 내부 Invoke는 UTF-8 JSON을 JsonUtils로 읽고 쓰는 방식으로 구현할 예정입니다. 별도의 공통 결제 응답 DTO, 토큰 유틸리티, SQS 유틸리티는 요청하지 않습니다. 인증 정보, 원본 토큰, 승객 정보, SQL 오류가 로그나 외부 오류에 노출되지 않도록 예외 메시지도 확인해 주세요.

## 3. DB와 Worker 담당자에게 요청드리는 내용

- 현재 브랜치의 02-create-schema.sql에 booking_request와 복합 PK, 토큰·예약 ID UNIQUE, FK가 있습니다. 실제 Aurora 적용 여부 및 결제 계정의 booking_request SELECT/INSERT/UPDATE와 예약 목록 조회 권한은 별도 확인이 필요합니다.
- request_id 컬럼은 utf8mb4_unicode_ci를 상속합니다. DB가 같은 것으로 보는 문자열도 FIFO는 서로 다른 바이트로 해시할 수 있습니다. 신규 화면은 소문자 표준 UUID를 생성하고 서버도 같은 형식으로 제한해도 될까요? 기존 64자 이하 임의 문자열을 계속 지원해야 한다면 식별자 비교 정책을 먼저 맞춰 주세요. cognito_sub는 인증 원문을 사용합니다.
- 동일 키는 DB 트랜잭션에서 행 잠금과 PK 충돌 재조회로 처리합니다. 해시 불일치는 409, 일치하는 최종 상태는 200으로 재사용합니다. outcome은 해시에 포함되지 않으므로 이미 승인된 키를 DECLINE/CANCEL로 다시 보내면 취소됐다는 잘못된 응답을 피하기 위해 409 REQUEST_OUTCOME_CONFLICT를 제안합니다. 신규 거절·취소 후 다른 시도에는 새 ID를 사용합니다.
- Worker가 CONFIRMED를 기록할 때 reservation_id를 반드시 함께 저장해 주세요. 결제 Lambda는 reservation_id와 소유자로 reservation을 조회해 6자리 pnr을 가져오는 안입니다. SEAT_CONFLICT와 FAILED는 상태별 고정 오류 메시지로 변환합니다. 이 방식이면 result_data가 null이어도 되며 내부 JSON 전체를 화면으로 전달하지 않습니다. result_data를 유일한 응답 원본으로 사용한다면 상태별 JSON 예시가 필요합니다.
- Worker는 booking_request 잠금 후 소유자, ID, 해시와 최종 상태를 검증하고 좌석을 일정한 순서로 잠가 주세요. 영구적 메시지 오류, 해시 불일치, 지원하지 않는 버전은 정상 요청을 FAILED로 덮어쓰지 않도록 처리 방침을 공유해 주세요. DLQ 이동 후 상태 변경은 운영자가 담당합니다.

## 4. 토큰과 FIFO 정책 제안

- SecureRandom 32바이트를 패딩 없는 Base64 URL로 인코딩합니다. DB에는 반환 문자열의 UTF-8 바이트를 SHA-256으로 해시한 32바이트만 저장합니다. 동일 사용자·ID·해시의 PENDING 재접수 시 잠금 안에서 새 해시로 교체하고 커밋합니다. 이전 토큰은 즉시 404입니다. 최종 상태에서는 교체하지 않습니다.
- 동시 재시도 시 마지막 커밋의 토큰만 유효합니다. 응답 순서는 달라질 수 있습니다. 화면은 중복 요청을 막고, 404 또는 응답 유실 시 동일한 요청으로만 복구합니다. 무한 자동 재시도는 하지 않습니다. 토큰 만료 기간은 별도 합의가 없어 임의로 추가하지 않습니다.
- MessageGroupId는 SHA-256(UTF-8(sub)), MessageDeduplicationId는 SHA-256(UTF-8(sub) + 단일 0x00 바이트 + UTF-8(request_id))의 소문자 HEX로 제안합니다. 양쪽 식별자에 NUL을 허용하지 않습니다. 본문은 ReservationRequest만 사용합니다.
- 커밋 후 전송 전에 중단되면 현재 테이블의 해시만으로 원래 승객과 좌석을 복원할 수 없습니다. 화면이 동일 요청을 보존하고 재접수하는 방식에 동의하는지 확인 부탁드립니다. 원본 요청을 잃어버린 장기 PENDING은 자동 재전송이 불가능하므로 운영 확인 대상입니다. FIFO 중복 제거 기간 이후에도 Worker의 DB 검증이 필요합니다.

## 5. API·인프라 및 화면 담당 범위

- GET /reservations는 Cognito 본인만 조회하고 최상위 reservations 배열을 반환하는 안입니다. 항목은 reservation_id, pnr, status, legs를 포함하고 각 구간은 flight_id, number, from, to, date, seats를 포함합니다. 예약 원장의 CONFIRMED, PARTIALLY_CANCELLED, CANCELLED와 요청 상태를 구분합니다. 취소된 좌석은 null을 제외하고 빈 배열을 허용합니다. 날짜 기준, 구간 정렬, 목록 페이지 처리 여부를 확인해 주세요.
- API Gateway에서 외부 /reserve를 제거하고 /payments 모델을 변경하며 /payments/result와 /reservations를 같은 결제 함수에 연결합니다. 결제 함수의 라우팅 기준은 HTTP 메서드와 API Gateway resource입니다. 각 프록시 통합의 invoke_arn과 호출 권한을 확인합니다.
- 결제에 CREATE_RESERVATION_FUNCTION_NAME, 예약 접수에 SQS_QUEUE_URL을 전달합니다. Terraform의 실제 함수명과 큐 URL을 사용합니다. 결제 역할은 대상 함수에만 lambda:InvokeFunction, 접수 역할은 대상 큐에만 sqs:SendMessage를 부여합니다. 프라이빗 서브넷에서 Lambda API와 SQS 접근 경로 및 SDK 재시도 시간 예산을 확인합니다.
- 화면은 승객 이름 입력과 승객별 좌석 매핑을 추가하고 request_id, confirmation_token, pnr, FAILED와 HTTP 200 직접 결과를 처리해야 합니다. 새로고침 후 재시도 시 승객까지 일치해야 하며 토큰과 개인정보는 로그에 남기지 않습니다. API Gateway·프론트 변경은 공통 모듈 담당자에게 요청하는 작업이 아닙니다.

## 6. 합의 후 공동 테스트

1. 같은 승객·좌석의 순서와 공백 및 유니코드 표기만 바꾼 요청은 같은 해시, 구간 순서를 바꾼 요청은 다른 해시인지 확인합니다.
2. 같은 ID 동시 승인, 다른 해시 재사용, 토큰 교체, 타인 토큰 조회, 최종 상태 재접수를 확인합니다.
3. 커밋 직후 중단, 큐 응답 유실, 5분 이후 중복 전송, 두 사용자의 같은 좌석 경합에서도 한 좌석에 예약이 하나만 확정되는지 확인합니다.
4. 왕복 한 구간 충돌 시 부분 예약이 남지 않는지, 결과 조회 시간 초과 후 상태가 유지되는지, 예약 목록과 PNR이 일치하는지 확인합니다.
