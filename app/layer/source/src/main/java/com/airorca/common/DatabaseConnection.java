/* 각 Lambda에서 RDS Proxy를 통해 Aurora MySQL에 접속하기 위한 공통 DB 연결 클래스 */
package com.airorca.common;

import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.Properties;

import com.airorca.common.dto.DatabaseCredentials;

/**
 * ============================================================ Air Orca -
 * Common Database Connection
 * ============================================================
 *
 * 역할: - Terraform 환경변수를 기반으로 DB 접속 정보 조회 - SecretProvider를 통한 DB 인증 정보 조회 - RDS
 * Proxy를 통한 Aurora MySQL JDBC 연결 - TLS 인증서 및 호스트명 검증 - DB 세션 시간대 UTC 설정 - DB 인증
 * 실패 시 Secret 갱신 및 제한적 재시도
 *
 * 트랜잭션 정책: - Connection 생성 및 반환만 담당 - COMMIT 및 ROLLBACK을 직접 수행하지 않음 -
 * AutoCommit 설정은 개별 Lambda에서 관리 - Connection 종료는 호출한 Lambda에서 담당
 *
 * 사용 대상: - search_flights - get_seat_availability - process_reservation -
 * handle_payment
 */
public final class DatabaseConnection {

    // ========================================================
    // 1. Terraform DB 환경변수 설정
    // ========================================================
    // Lambda별 RDS Proxy Endpoint
    private static final String DB_HOST_ENV = "DB_HOST";

    // MySQL 접속 포트
    private static final String DB_PORT_ENV = "DB_PORT";

    // 사용할 데이터베이스 스키마
    private static final String DB_NAME_ENV = "DB_NAME";

    // ========================================================
    // 2. JDBC 연결 설정
    // ========================================================
    // DB 연결 제한 시간: 2초 (밀리초 단위)
    private static final int CONNECT_TIMEOUT_MS = 2000;

    // DB 소켓 읽기 제한 시간: 5초 (밀리초 단위)
    private static final int SOCKET_TIMEOUT_MS = 5000;

    // MySQL 사용자 인증 실패 오류 코드
    private static final int MYSQL_ACCESS_DENIED = 1045;

    // SQL 표준 인증 실패 상태 코드
    private static final String AUTH_FAILURE_SQL_STATE = "28000";

    /**
     * 유틸리티 클래스의 인스턴스 생성 방지
     *
     * 모든 DB 연결 기능은 static 메서드로 제공한다.
     */
    private DatabaseConnection() {
    }

    /**
     * RDS Proxy를 통한 JDBC Connection 생성
     *
     * Reader 또는 Writer Endpoint는 Lambda별 Terraform 환경변수에 따라 자동으로 결정된다.
     *
     * DB 인증 실패 시 Secret 캐시를 초기화하고 최신 인증 정보를 조회하여 한 번만 재시도한다.
     *
     * @return Aurora MySQL JDBC Connection
     * @throws SQLException DB 연결 또는 인증 정보 조회 실패
     */
    public static Connection getConnection() throws SQLException {

        // Terraform 환경변수 기반 JDBC URL 생성
        String jdbcUrl = buildJdbcUrl();

        // Secrets Manager에서 DB 인증 정보 조회
        DatabaseCredentials credentials = getCredentials();

        try {

            // 최초 DB 연결 시도
            return openConnection(jdbcUrl, credentials);

        } catch (SQLException firstException) {

            // DB 인증 오류가 아닌 경우 재시도하지 않음
            if (!isAuthenticationFailure(firstException)) {
                throw firstException;
            }

            // 기존 Secret 캐시 제거
            // 비밀번호 변경 또는 Secret Rotation에 대응
            SecretProvider.invalidateCache();

            try {

                // Secrets Manager에서 최신 DB 인증 정보 조회
                DatabaseCredentials refreshedCredentials
                        = getCredentials();

                // 새로운 인증 정보를 이용하여 한 번만 재시도
                return openConnection(
                        jdbcUrl,
                        refreshedCredentials
                );

            } catch (SQLException retryException) {

                // 최초 연결 실패 정보도 함께 보존
                retryException.addSuppressed(firstException);

                // 재시도까지 실패하면 호출한 Lambda에서 처리
                throw retryException;
            }
        }
    }

    /**
     * Terraform 환경변수를 기반으로 JDBC URL 생성
     *
     * Secret 내부의 host 또는 port는 사용하지 않는다. 반드시 Lambda에 설정된 RDS Proxy 주소를 사용한다.
     *
     * @return MySQL JDBC URL
     * @throws SQLException 환경변수 누락 또는 잘못된 설정
     */
    private static String buildJdbcUrl() throws SQLException {

        // RDS Proxy Endpoint 조회
        String host = getRequiredEnvironmentVariable(DB_HOST_ENV);

        // MySQL 접속 포트 조회
        String portValue
                = getRequiredEnvironmentVariable(DB_PORT_ENV);

        // 데이터베이스 이름 조회
        String databaseName
                = getRequiredEnvironmentVariable(DB_NAME_ENV);

        // ====================================================
        // 1. DB_HOST 검증
        // ====================================================
        // RDS Proxy의 DNS 호스트명만 허용한다.
        // 프로토콜, URL 옵션 및 불필요한 문자가 포함되면 거부한다.
        if (!host.matches("[A-Za-z0-9.-]+")) {

            throw new SQLException(
                    "DB_HOST contains invalid characters."
            );
        }

        // ====================================================
        // 2. DB_PORT 검증
        // ====================================================
        int port;

        try {

            // 환경변수 문자열을 정수로 변환
            port = Integer.parseInt(portValue);

        } catch (NumberFormatException e) {

            throw new SQLException(
                    "DB_PORT must be a valid integer.",
                    e
            );
        }

        // TCP 포트 허용 범위 검증
        if (port < 1 || port > 65535) {

            throw new SQLException(
                    "DB_PORT is outside the valid range."
            );
        }

        // ====================================================
        // 3. DB_NAME 검증
        // ====================================================
        // 현재 프로젝트의 DB 스키마 이름 규칙 적용
        // JDBC URL에 불필요한 옵션이 삽입되지 않도록 제한
        if (!databaseName.matches("[A-Za-z0-9_]+")) {

            throw new SQLException(
                    "DB_NAME contains invalid characters."
            );
        }

        // ====================================================
        // 4. JDBC URL 생성
        // ====================================================
        // 사용자명과 비밀번호는 JDBC URL에 포함하지 않는다.
        // 인증 정보 및 JDBC 옵션은 Properties를 통해 전달한다.
        return "jdbc:mysql://"
                + host
                + ":"
                + port
                + "/"
                + databaseName;
    }

    /**
     * SecretProvider를 통한 DB 인증 정보 조회
     *
     * Secrets Manager 관련 오류를 SQLException으로 변환하여 개별 Lambda에서 일관된 예외 처리가 가능하도록
     * 한다.
     *
     * @return DB 인증 정보 객체
     * @throws SQLException 인증 정보 조회 실패
     */
    private static DatabaseCredentials getCredentials()
            throws SQLException {

        try {

            // 캐시된 인증 정보 또는 최신 Secret 조회
            return SecretProvider.getDatabaseCredentials();

        } catch (RuntimeException e) {

            // 인증 정보 조회 실패를 JDBC 예외로 변환
            // 실제 인증 정보는 오류 메시지에 포함하지 않는다.
            throw new SQLException(
                    "Failed to obtain database credentials.",
                    e
            );
        }
    }

    /**
     * JDBC Connection 생성
     *
     * TLS, 시간대, 문자 인코딩 및 Timeout 설정을 적용한다.
     *
     * @param jdbcUrl RDS Proxy JDBC URL
     * @param credentials DB 사용자명 및 비밀번호
     * @return 생성된 JDBC Connection
     * @throws SQLException JDBC 연결 실패
     */
    private static Connection openConnection(
            String jdbcUrl,
            DatabaseCredentials credentials)
            throws SQLException {

        Properties properties = new Properties();

        // ====================================================
        // 1. DB 인증 정보 설정
        // ====================================================
        // Secrets Manager에서 조회한 DB 사용자명
        properties.setProperty(
                "user",
                credentials.getUsername()
        );

        // Secrets Manager에서 조회한 DB 비밀번호
        properties.setProperty(
                "password",
                credentials.getPassword()
        );

        // ====================================================
        // 2. TLS 보안 설정
        // ====================================================
        // TLS 연결 강제
        // 서버 인증서의 신뢰 체인 및 호스트명 검증
        properties.setProperty(
                "sslMode",
                "VERIFY_IDENTITY"
        );

        // 별도의 TrustStore가 지정되지 않은 경우
        // JVM 기본 TrustStore 사용
        properties.setProperty(
                "fallbackToSystemTrustStore",
                "true"
        );

        // ====================================================
        // 3. DB 시간대 설정
        // ====================================================
        // JDBC 연결 시간대를 UTC로 지정
        // 숫자 오프셋을 사용하여 MySQL 시간대 테이블 의존 방지
        properties.setProperty(
                "connectionTimeZone",
                "+00:00"
        );

        // 실제 MySQL 세션의 time_zone도 UTC로 설정
        properties.setProperty(
                "forceConnectionTimeZoneToSession",
                "true"
        );

        // 시간대 변환 시 실제 시각 정보 유지
        properties.setProperty(
                "preserveInstants",
                "true"
        );

        // ====================================================
        // 4. 문자 인코딩 설정
        // ====================================================
        // 한글 승객 이름 및 기타 문자열 처리
        properties.setProperty(
                "characterEncoding",
                "UTF-8"
        );

        // ====================================================
        // 5. JDBC Timeout 설정
        // ====================================================
        // TCP 연결 제한 시간
        properties.setProperty(
                "connectTimeout",
                String.valueOf(CONNECT_TIMEOUT_MS)
        );

        // 네트워크 소켓 읽기 제한 시간
        properties.setProperty(
                "socketTimeout",
                String.valueOf(SOCKET_TIMEOUT_MS)
        );

        // ====================================================
        // 6. JDBC 안전 설정
        // ====================================================
        // 드라이버의 자동 재연결 비활성화
        // 트랜잭션 도중 연결이 끊긴 경우 자동 재연결하지 않음
        properties.setProperty(
                "autoReconnect",
                "false"
        );

        // 하나의 SQL 문자열에 여러 SQL 문 실행 방지
        properties.setProperty(
                "allowMultiQueries",
                "false"
        );

        // ====================================================
        // 7. JDBC Connection 생성 및 반환
        // ====================================================
        try {

            // RDS Proxy를 통한 Aurora MySQL 연결
            // COMMIT, ROLLBACK 및 AutoCommit 변경은 수행하지 않는다.
            return DriverManager.getConnection(
                    jdbcUrl,
                    properties
            );

        } finally {

            // 연결 시도가 끝나면 임시 Properties의 인증 정보 제거
            // SecretProvider의 인증 정보 캐시에는 영향을 주지 않는다.
            properties.clear();
        }
    }

    /**
     * 필수 환경변수 조회
     *
     * 환경변수가 누락되거나 공백인 경우 연결을 중단한다.
     *
     * @param name 환경변수명
     * @return 환경변수 값
     * @throws SQLException 환경변수 누락
     */
    private static String getRequiredEnvironmentVariable(
            String name)
            throws SQLException {

        String value = System.getenv(name);

        // 환경변수 누락 및 공백 검증
        if (value == null || value.isBlank()) {

            throw new SQLException(
                    "Required environment variable is missing: " + name
            );
        }

        return value.trim();
    }

    /**
     * DB 인증 실패 여부 확인
     *
     * 인증 실패인 경우에만 Secret을 갱신하여 재시도한다. 네트워크 오류, SQL 오류 및 기타 DB 오류는 재시도하지 않는다.
     *
     * @param exception JDBC 연결 과정에서 발생한 예외
     * @return 인증 실패 여부
     */
    private static boolean isAuthenticationFailure(
            SQLException exception) {

        // MySQL 오류 코드 또는 SQLState 기준으로 확인
        return exception.getErrorCode() == MYSQL_ACCESS_DENIED
                || AUTH_FAILURE_SQL_STATE.equals(
                        exception.getSQLState()
                );
    }
}
