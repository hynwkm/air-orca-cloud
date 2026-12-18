-- ============================================================
-- AIR ORCA - Flight and Flight Seat Initial Data
-- ============================================================
-- 목적: 항공편 검색, 좌석 조회 및 예약 처리 Lambda 초기 데이터 생성
-- 대상: MySQL 8.0 / AWS Aurora MySQL, flight 및 flight_seat
-- 기준: 3개 왕복 노선 / 하루 6개 항공편 / 30일
--       항공편 180개 / 좌석 33,120개
-- 기존 DB 스키마 및 인덱스 변경 없음. 기존 데이터 덮어쓰기 없음.
-- 실제 구축 환경에서는 Aurora Writer에서만 실행한다.
-- 동일 스크립트를 여러 세션에서 동시에 실행하지 않는다.
-- ============================================================

USE airline;

SET NAMES utf8mb4;

SET SESSION time_zone = '+00:00';

-- ============================================================
-- 1. 초기 데이터 생성 기간 설정
-- ============================================================
-- 한국 현지 날짜 기준 다음 날부터 30일간 생성한다.
SET
    @seed_start_date = DATE(
        UTC_TIMESTAMP() + INTERVAL 9 HOUR
    ) + INTERVAL 1 DAY;

SET @seed_days = 30;

SET
    @seed_end_date = DATE_ADD(
        @seed_start_date,
        INTERVAL(@seed_days - 1) DAY
    );

SELECT
    @seed_start_date AS start_date,
    @seed_end_date AS end_date,
    @seed_days AS total_days;

-- ============================================================
-- 2. 노선별 기본 데이터 정의
-- ============================================================
-- 임시 테이블은 현재 DB 연결에서만 사용한다.
DROP TEMPORARY TABLE IF EXISTS tmp_seed_routes;

CREATE TEMPORARY TABLE tmp_seed_routes (
    flight_no VARCHAR(8) NOT NULL,
    origin_code CHAR(3) NOT NULL,
    destination_code CHAR(3) NOT NULL,
    departure_local_time TIME NOT NULL,
    arrival_local_time TIME NOT NULL,
    total_seats INT NOT NULL,
    blocked_seats INT NOT NULL,
    fare_krw INT UNSIGNED NOT NULL,
    PRIMARY KEY (flight_no)
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci;

-- 기존 프론트엔드 노선 및 운임을 사용한다.
INSERT INTO
    tmp_seed_routes (
        flight_no,
        origin_code,
        destination_code,
        departure_local_time,
        arrival_local_time,
        total_seats,
        blocked_seats,
        fare_krw
    )
VALUES
    -- 김포 ↔ 제주
    (
        'WA101',
        'GMP',
        'CJU',
        '09:00:00',
        '10:10:00',
        189,
        2,
        59000
    ),
    (
        'WA102',
        'CJU',
        'GMP',
        '14:00:00',
        '15:10:00',
        189,
        2,
        59000
    ),
    -- 인천 ↔ 나리타
    (
        'WA201',
        'ICN',
        'NRT',
        '09:00:00',
        '11:30:00',
        174,
        2,
        119000
    ),
    (
        'WA202',
        'NRT',
        'ICN',
        '14:00:00',
        '16:30:00',
        174,
        2,
        119000
    ),
    -- 인천 ↔ 간사이
    (
        'WA301',
        'ICN',
        'KIX',
        '09:00:00',
        '10:50:00',
        189,
        3,
        109000
    ),
    (
        'WA302',
        'KIX',
        'ICN',
        '14:00:00',
        '15:50:00',
        189,
        3,
        109000
    );

-- ============================================================
-- 3. 날짜별 운항 계획 생성
-- ============================================================
DROP TEMPORARY TABLE IF EXISTS tmp_seed_flights;

CREATE TEMPORARY TABLE tmp_seed_flights (
    flight_no VARCHAR(8) NOT NULL,
    origin_code CHAR(3) NOT NULL,
    destination_code CHAR(3) NOT NULL,
    departure_local_date DATE NOT NULL,
    departure_at_utc DATETIME(6) NOT NULL,
    arrival_at_utc DATETIME(6) NOT NULL,
    total_seats INT NOT NULL,
    blocked_seats INT NOT NULL,
    fare_krw INT UNSIGNED NOT NULL,
    PRIMARY KEY (
        flight_no,
        departure_local_date
    )
) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4 COLLATE = utf8mb4_unicode_ci;

-- Recursive CTE로 날짜를 생성하고 일일 6개 항공편과 결합한다.
INSERT INTO
    tmp_seed_flights (
        flight_no,
        origin_code,
        destination_code,
        departure_local_date,
        departure_at_utc,
        arrival_at_utc,
        total_seats,
        blocked_seats,
        fare_krw
    )
WITH RECURSIVE
    seed_dates AS (
        SELECT CAST(@seed_start_date AS DATE) AS flight_date
        UNION ALL
        SELECT DATE_ADD(flight_date, INTERVAL 1 DAY)
        FROM seed_dates
        WHERE
            flight_date < @seed_end_date
    )
SELECT r.flight_no, r.origin_code, r.destination_code, d.flight_date,
    -- 한국 및 일본 현지 시각을 UTC로 변환한다.
    TIMESTAMP(
        d.flight_date, r.departure_local_time
    ) - INTERVAL 9 HOUR, TIMESTAMP(
        d.flight_date, r.arrival_local_time
    ) - INTERVAL 9 HOUR, r.total_seats, r.blocked_seats, r.fare_krw
FROM seed_dates d
    CROSS JOIN tmp_seed_routes r;

-- ============================================================
-- 4. 트랜잭션 시작
-- ============================================================
START TRANSACTION;

-- ============================================================
-- 5. flight 테이블 초기 데이터 생성
-- ============================================================
INSERT INTO
    flight (
        flight_no,
        origin_code,
        destination_code,
        departure_local_date,
        departure_at_utc,
        arrival_at_utc,
        flight_status
    )
SELECT s.flight_no, s.origin_code, s.destination_code, s.departure_local_date, s.departure_at_utc, s.arrival_at_utc, 'SCHEDULED'
FROM tmp_seed_flights s
    -- 동일 날짜, 노선 및 항공편명이 존재하면 기존 데이터를 유지한다.
WHERE
    NOT EXISTS (
        SELECT 1
        FROM flight f
        WHERE
            f.flight_no = s.flight_no
            AND f.origin_code = s.origin_code
            AND f.destination_code = s.destination_code
            AND f.departure_local_date = s.departure_local_date
    )
ORDER BY s.departure_local_date, s.flight_no;

SELECT ROW_COUNT() AS inserted_flights;

-- ============================================================
-- 6. flight_seat 테이블 초기 데이터 생성
-- ============================================================
-- 189석: 1A ~ 31F, 32A ~ 32C
-- 174석: 1A ~ 29F
-- 프론트엔드 seatCodes()와 동일하게 행 번호 및 A~F를 조합한다.
INSERT INTO
    flight_seat (
        flight_id,
        seat_no,
        cabin_class,
        sale_status,
        fare_krw
    )
WITH RECURSIVE
    seat_sequence AS (
        SELECT 0 AS n
        UNION ALL
        SELECT n + 1
        FROM seat_sequence
        WHERE
            n < 188
    ),
    seat_codes AS (
        SELECT n, CONCAT(
                (n DIV 6) + 1, SUBSTRING('ABCDEF', MOD(n, 6) + 1, 1)
            ) AS seat_no
        FROM seat_sequence
    )
SELECT
    f.flight_id,
    sc.seat_no,
    'ECONOMY',
    -- 노선별 최초 2개 또는 3개 좌석은 판매 차단한다.
    CASE
        WHEN sc.n < s.blocked_seats THEN 'BLOCKED'
        ELSE 'OPEN'
    END,
    s.fare_krw
FROM
    tmp_seed_flights s
    -- 기존 항공편의 시간은 유지하고, 편명/노선/날짜로 연결하여 누락된 좌석을 추가한다.
    INNER JOIN flight f ON f.flight_no = s.flight_no
    AND f.origin_code = s.origin_code
    AND f.destination_code = s.destination_code
    AND f.departure_local_date = s.departure_local_date
    INNER JOIN seat_codes sc ON sc.n < s.total_seats
    -- 이미 등록된 좌석은 변경하거나 재생성하지 않는다.
    LEFT JOIN flight_seat fs ON fs.flight_id = f.flight_id
    AND fs.seat_no = sc.seat_no
WHERE
    fs.flight_id IS NULL
    AND f.flight_status = 'SCHEDULED'
ORDER BY f.flight_id, sc.n;

SELECT ROW_COUNT() AS inserted_seats;

-- ============================================================
-- 7. 트랜잭션 완료
-- ============================================================
COMMIT;

-- ============================================================
-- 8. 초기 데이터 생성 결과 검증
-- ============================================================
SELECT COUNT(*) AS total_flights
FROM flight
WHERE
    departure_local_date BETWEEN @seed_start_date AND @seed_end_date
    AND flight_no IN (
        'WA101',
        'WA102',
        'WA201',
        'WA202',
        'WA301',
        'WA302'
    );

SELECT
    COUNT(*) AS total_seats,
    SUM(
        CASE
            WHEN fs.sale_status = 'OPEN' THEN 1
            ELSE 0
        END
    ) AS open_seats,
    SUM(
        CASE
            WHEN fs.sale_status = 'BLOCKED' THEN 1
            ELSE 0
        END
    ) AS blocked_seats
FROM flight_seat fs
    INNER JOIN flight f ON f.flight_id = fs.flight_id
WHERE
    f.departure_local_date BETWEEN @seed_start_date AND @seed_end_date
    AND f.flight_no IN (
        'WA101',
        'WA102',
        'WA201',
        'WA202',
        'WA301',
        'WA302'
    );

-- ============================================================
-- 9. 임시 테이블 정리
-- ============================================================
DROP TEMPORARY TABLE IF EXISTS tmp_seed_flights;

DROP TEMPORARY TABLE IF EXISTS tmp_seed_routes;