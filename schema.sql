-- ============================================================
-- AIR ORCA - Airline Reservation Database
-- Target DB : MySQL 8.0
-- Schema    : 연결 시 선택한 DB (Aurora: airline / Docker: MYSQL_DATABASE)
-- Purpose   : AWS Aurora MySQL
--             -> MySQL Native Replication
--             -> On-premises MySQL Replica
--
-- 사용 경로:
--   Aurora 초기화 Lambda 패키지에 schema.sql로 포함합니다.
--   온프레미스 Compose는 02-create-schema.sql로 마운트합니다.
--
-- 주의:
--   Docker에서는 최초 데이터 디렉터리 초기화 시에만 자동 실행합니다.
--   온프레미스 단독 DB 테스트용이며, 실제 복제 구성 시에는
--   스키마 초기화 마운트를 제거하고 Source의 일관된 스냅샷을 복원합니다.
--   수동 실행 시 mysql --database=<DB명> 옵션으로 DB를 지정합니다.
-- ============================================================

SET NAMES utf8mb4;

-- ============================================================
-- 1. flight
-- 운항편 정보
-- ============================================================

CREATE TABLE IF NOT EXISTS flight (
    flight_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '운항편 고유 ID',
    flight_no VARCHAR(8) NOT NULL COMMENT '고객에게 표시할 항공편명',
    origin_code CHAR(3) NOT NULL COMMENT '출발 공항 코드',
    destination_code CHAR(3) NOT NULL COMMENT '도착 공항 코드',
    departure_local_date DATE NOT NULL COMMENT '출발 공항 현지 기준 검색일',
    departure_at_utc DATETIME NOT NULL COMMENT '출발 예정 UTC 시각',
    arrival_at_utc DATETIME NOT NULL COMMENT '도착 예정 UTC 시각',
    flight_status ENUM(
        'SCHEDULED',
        'DEPARTED',
        'CANCELLED'
    ) NOT NULL DEFAULT 'SCHEDULED' COMMENT '운항 상태',
    PRIMARY KEY (flight_id),
    INDEX idx_flight_search (
        origin_code,
        destination_code,
        departure_local_date,
        departure_at_utc
    ),
    CONSTRAINT chk_flight_route CHECK (
        origin_code <> destination_code
    ),
    CONSTRAINT chk_flight_time CHECK (
        arrival_at_utc > departure_at_utc
    )
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci COMMENT = '날짜별 실제 운항편';

-- ============================================================
-- 2. flight_seat
-- 운항편별 좌석 목록
-- ============================================================

CREATE TABLE IF NOT EXISTS flight_seat (
    flight_id BIGINT UNSIGNED NOT NULL COMMENT '운항편 ID',
    seat_no VARCHAR(4) NOT NULL COMMENT '좌석 번호',
    cabin_class ENUM('ECONOMY', 'BUSINESS') NOT NULL COMMENT '좌석 등급',
    sale_status ENUM('OPEN', 'BLOCKED') NOT NULL DEFAULT 'OPEN' COMMENT '판매 가능 여부',
    fare_krw INT UNSIGNED NOT NULL COMMENT '현재 판매 운임(원)',
    PRIMARY KEY (flight_id, seat_no),
    CONSTRAINT fk_flight_seat_flight FOREIGN KEY (flight_id) REFERENCES flight (flight_id) ON UPDATE RESTRICT ON DELETE RESTRICT
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci COMMENT = '운항편별 좌석 목록';

-- ============================================================
-- 3. reservation
-- 예약 원장
-- ============================================================

CREATE TABLE IF NOT EXISTS reservation (
    reservation_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '내부 예약 ID',
    pnr CHAR(6) NOT NULL COMMENT '고객 예약번호',
    cognito_sub VARCHAR(128) NOT NULL COMMENT '인증된 예약 소유자 식별자',
    status ENUM(
        'CONFIRMED',
        'PARTIALLY_CANCELLED',
        'CANCELLED'
    ) NOT NULL DEFAULT 'CONFIRMED' COMMENT '예약 전체 상태',
    version INT UNSIGNED NOT NULL DEFAULT 1 COMMENT '예약 변경 버전',
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '예약 생성 UTC 시각',
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '예약 최종 수정 UTC 시각',
    PRIMARY KEY (reservation_id),
    UNIQUE KEY uk_reservation_pnr (pnr),
    INDEX idx_reservation_cognito_sub (cognito_sub),
    CONSTRAINT chk_reservation_version CHECK (version >= 1)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci COMMENT = '고객 예약 원장';

-- ============================================================
-- 4. reservation_item
-- 예약별 승객 및 구간 상세
-- ============================================================


CREATE TABLE IF NOT EXISTS reservation_item (
    item_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT
        COMMENT '예약 상세 ID',

    reservation_id BIGINT UNSIGNED NOT NULL
        COMMENT '예약 ID',

    passenger_ref SMALLINT UNSIGNED NOT NULL
        COMMENT '예약 내 승객 식별 번호',

    family_name VARCHAR(50) NOT NULL
        COMMENT '승객 성',

    given_name VARCHAR(50) NOT NULL
        COMMENT '승객 이름',

    flight_id BIGINT UNSIGNED NOT NULL
        COMMENT '운항편 ID',

    seat_no VARCHAR(4) NULL
        COMMENT '배정 좌석 번호. 취소 시 NULL',

    leg_status ENUM(
        'CONFIRMED',
        'CANCELLED'
    ) NOT NULL DEFAULT 'CONFIRMED'
        COMMENT '구간 예약 상태',

    booked_fare_krw INT UNSIGNED NOT NULL
        COMMENT '예약 확정 당시 운임',

    PRIMARY KEY (item_id),

-- 같은 운항편의 같은 좌석은 두 예약에 중복 배정할 수 없음.
-- MySQL은 UNIQUE 인덱스에서 NULL을 여러 건 허용하므로
-- 취소된 예약 상세는 seat_no=NULL로 여러 건 저장 가능.
UNIQUE KEY uk_flight_seat_assignment (flight_id, seat_no),
INDEX idx_reservation_item_reservation (reservation_id),
INDEX idx_reservation_item_flight (flight_id),
CONSTRAINT fk_reservation_item_reservation FOREIGN KEY (reservation_id) REFERENCES reservation (reservation_id) ON UPDATE RESTRICT ON DELETE RESTRICT,

-- 좌석 번호가 실제 해당 운항편의 좌석 목록에 존재해야 함.
CONSTRAINT fk_reservation_item_flight_seat FOREIGN KEY (flight_id, seat_no) REFERENCES flight_seat (flight_id, seat_no) ON UPDATE RESTRICT ON DELETE RESTRICT,

-- 확정 상태이면 좌석 필수, 취소 상태이면 좌석 NULL.


CONSTRAINT chk_reservation_item_seat_status
        CHECK (
            (
                leg_status = 'CONFIRMED'
                AND seat_no IS NOT NULL
            )
            OR
            (
                leg_status = 'CANCELLED'
                AND seat_no IS NULL
            )
        )

) ENGINE=InnoDB
    DEFAULT CHARSET=utf8mb4
    COLLATE=utf8mb4_unicode_ci
    COMMENT='예약별 승객 및 운항 구간 상세';

-- ============================================================
-- 5. operation_log
-- 좌석 변경 및 업무 요청 이력
-- ============================================================


CREATE TABLE IF NOT EXISTS operation_log (
    log_id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT
        COMMENT '로그 식별자',

    actor_type ENUM(
        'CUSTOMER',
        'STAFF',
        'SYSTEM'
    ) NOT NULL
        COMMENT '처리 주체 유형',

    actor_ref VARCHAR(128) NOT NULL
        COMMENT '처리 주체 식별자',

    operation VARCHAR(32) NOT NULL
        COMMENT '처리 작업',

    request_key VARCHAR(64) NOT NULL
        COMMENT '재시도 식별 키',

    request_hash BINARY(32) NOT NULL
        COMMENT '요청 내용 SHA-256 해시',

    reservation_id BIGINT UNSIGNED NOT NULL
        COMMENT '예약 ID',

    flight_id BIGINT UNSIGNED NOT NULL
        COMMENT '운항편 ID',

    before_data JSON NULL
        COMMENT '변경 전 데이터',

    after_data JSON NULL
        COMMENT '변경 후 데이터',

    result_data JSON NULL
        COMMENT '재전송 시 반환할 처리 결과',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        COMMENT '로그 생성 UTC 시각',

    PRIMARY KEY (log_id),

-- 같은 주체가 같은 작업 키로 중복 요청하는 것을 방지.


UNIQUE KEY uk_operation_idempotency (
        actor_type,
        actor_ref,
        operation,
        request_key
    ),

    INDEX idx_operation_reservation (reservation_id),

    INDEX idx_operation_flight (flight_id),

    CONSTRAINT fk_operation_log_reservation
        FOREIGN KEY (reservation_id)
        REFERENCES reservation (reservation_id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,

    CONSTRAINT fk_operation_log_flight
        FOREIGN KEY (flight_id)
        REFERENCES flight (flight_id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT

) ENGINE=InnoDB
    DEFAULT CHARSET=utf8mb4
    COLLATE=utf8mb4_unicode_ci
    COMMENT='좌석 변경 및 업무 요청 이력';

-- ============================================================
-- 6. replication_heartbeat
-- AWS와 온프레미스 DB의 복제 상태 확인 신호
-- ============================================================

CREATE TABLE IF NOT EXISTS replication_heartbeat (
    stream_id VARCHAR(32) NOT NULL COMMENT '복제 경로 식별자',
    sequence_no BIGINT UNSIGNED NOT NULL COMMENT '갱신할 때마다 증가하는 순번',
    source_at_utc DATETIME NOT NULL COMMENT '원본 DB에서 기록한 UTC 시각',
    PRIMARY KEY (stream_id)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci COMMENT = '복제 경로 상태 확인 신호';

-- ============================================================
-- 7. booking_request
-- SQS 비동기 예약 요청 및 처리 결과 관리
-- ============================================================


CREATE TABLE IF NOT EXISTS booking_request (
    request_id VARCHAR(64) NOT NULL
        COMMENT '예약 요청 식별 키',

    cognito_sub VARCHAR(128) NOT NULL
        COMMENT '인증된 예약 요청 소유자',

    request_hash BINARY(32) NOT NULL
        COMMENT '요청 내용 SHA-256 해시',

    confirmation_token_hash BINARY(32) NOT NULL
        COMMENT '결과 조회용 토큰 SHA-256 해시',

    status ENUM(
        'PENDING',
        'SEATS_HELD',
        'PAYMENT_PENDING',
        'CONFIRMED',
        'SEAT_CONFLICT',
        'EXPIRED',
        'FAILED'
    ) NOT NULL DEFAULT 'PENDING'
        COMMENT '비동기 예약 처리 상태',

    reservation_id BIGINT UNSIGNED NULL
        COMMENT '예약 확정 시 생성된 예약 ID',

    result_data JSON NULL
        COMMENT '예약 처리 결과 및 오류 정보',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        COMMENT '예약 요청 최초 기록 UTC 시각',

    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP
        COMMENT '예약 요청 최종 수정 UTC 시각',

-- 같은 사용자의 동일 예약 요청 중복 생성 방지
PRIMARY KEY (cognito_sub, request_id),

-- 결과 조회용 토큰 중복 방지
UNIQUE KEY uk_booking_request_token (confirmation_token_hash),

-- 하나의 확정 예약은 하나의 요청에만 연결
UNIQUE KEY uk_booking_request_reservation (reservation_id),

-- 처리 대기 및 실패 요청 조회
INDEX idx_booking_request_status_updated (status, updated_at),

-- 예약 확정 시 실제 예약 원장과 연결


CONSTRAINT fk_booking_request_reservation
        FOREIGN KEY (reservation_id)
        REFERENCES reservation (reservation_id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT

) ENGINE=InnoDB
    DEFAULT CHARSET=utf8mb4
    COLLATE=utf8mb4_unicode_ci
    COMMENT='SQS 비동기 예약 요청 및 처리 결과';

-- ============================================================
-- 8. seat_hold
-- 예약 처리 중 임시 좌석 점유 관리
-- ============================================================


CREATE TABLE IF NOT EXISTS seat_hold (
    flight_id BIGINT UNSIGNED NOT NULL
        COMMENT '운항편 ID',

    seat_no VARCHAR(4) NOT NULL
        COMMENT '임시 점유 좌석 번호',

    cognito_sub VARCHAR(128) NOT NULL
        COMMENT '좌석을 요청한 인증 사용자',

    request_id VARCHAR(64) NOT NULL
        COMMENT '좌석을 점유한 예약 요청 ID',

    expires_at DATETIME NOT NULL
        COMMENT '좌석 점유 만료 시각',

    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP
        COMMENT '좌석 점유 생성 시각',

-- 같은 운항편의 같은 좌석은 한 요청만 점유 가능


PRIMARY KEY (
        flight_id,
        seat_no
    ),

    INDEX idx_seat_hold_request (
        cognito_sub,
        request_id
    ),

    CONSTRAINT fk_seat_hold_flight_seat
        FOREIGN KEY (flight_id, seat_no)
        REFERENCES flight_seat (flight_id, seat_no)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT,

    CONSTRAINT fk_seat_hold_booking_request
        FOREIGN KEY (cognito_sub, request_id)
        REFERENCES booking_request (cognito_sub, request_id)
        ON UPDATE RESTRICT
        ON DELETE RESTRICT

) ENGINE=InnoDB
    DEFAULT CHARSET=utf8mb4
    COLLATE=utf8mb4_unicode_ci
    COMMENT='예약 결제 전 임시 좌석 점유';

-- ============================================================
-- 초기 스키마 생성 완료
-- ============================================================

SELECT
    TABLE_NAME,
    ENGINE,
    TABLE_COLLATION
FROM information_schema.TABLES
WHERE
    TABLE_SCHEMA = DATABASE()
    AND TABLE_TYPE = 'BASE TABLE'
ORDER BY TABLE_NAME;