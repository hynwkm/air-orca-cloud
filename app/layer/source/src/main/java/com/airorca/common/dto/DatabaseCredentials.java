/*  AWS Secrets Manager에서 조회한 DB 인증 정보를 관리하고, SecretProvider.java에서 DatabaseConnection.java로 전달하기 위한 공통 DTO */

package com.airorca.common.dto;

/**
 * ============================================================
 * Air Orca - Database Credentials DTO
 * ============================================================
 *
 * 역할:
 * - AWS Secrets Manager에서 조회한 DB 인증 정보 관리
 * - SecretProvider에서 DatabaseConnection으로 인증 정보 전달
 * - 인증 정보의 임의 변경 및 로그 노출 방지
 *
 * 사용 대상:
 * - search_flights
 * - get_seat_availability
 * - process_reservation
 * - handle_payment
 */
public final class DatabaseCredentials {

    // DB 접속 사용자명
    private final String username;

    // DB 접속 비밀번호
    private final String password;


    /**
     * DB 인증 정보 생성자
     *
     * @param username DB 접속 사용자명
     * @param password DB 접속 비밀번호
     * @throws IllegalArgumentException 인증 정보가 누락된 경우
     */
    public DatabaseCredentials(String username, String password) {

        // DB 사용자명 누락 및 공백 검증
        if (username == null || username.isBlank()) {
            throw new IllegalArgumentException(
                "Database username must not be blank."
            );
        }

        // DB 비밀번호 누락 및 공백 검증
        if (password == null || password.isBlank()) {
            throw new IllegalArgumentException(
                "Database password must not be blank."
            );
        }

        // 검증된 인증 정보를 객체에 저장
        // 실제 인증 정보가 변경되지 않도록 trim() 등을 적용하지 않음
        this.username = username;
        this.password = password;
    }


    /**
     * DB 사용자명 반환
     *
     * @return DB 접속 사용자명
     */
    public String getUsername() {
        return username;
    }


    /**
     * DB 비밀번호 반환
     *
     * JDBC 연결 생성 시에만 사용하며,
     * 반환된 비밀번호를 로그에 출력하지 않도록 주의
     *
     * @return DB 접속 비밀번호
     */
    public String getPassword() {
        return password;
    }


    /**
     * 객체의 문자열 표현 반환
     *
     * 인증 정보가 CloudWatch 또는 기타 로그에
     * 노출되지 않도록 사용자명과 비밀번호를 마스킹 처리
     *
     * @return 마스킹된 인증 정보 문자열
     */
    @Override
    public String toString() {
        return "DatabaseCredentials{"
            + "username='[REDACTED]', "
            + "password='[REDACTED]'"
            + "}";
    }
}
