/* AWS Secrets Manager에서 DB 인증 정보를 조회하는 공통 클래스 */
package com.airorca.common;

import java.time.Duration;

import com.airorca.common.dto.DatabaseCredentials;
import com.fasterxml.jackson.databind.JsonNode;

import software.amazon.awssdk.core.exception.SdkException;
import software.amazon.awssdk.services.secretsmanager.SecretsManagerClient;
import software.amazon.awssdk.services.secretsmanager.model.GetSecretValueRequest;
import software.amazon.awssdk.services.secretsmanager.model.GetSecretValueResponse;

/**
 * ============================================================ Air Orca - AWS
 * Secrets Manager Secret Provider
 * ============================================================
 *
 * - 5분 캐시 유효 시간, 전체 API 호출 3초 제한, 개별 호출 시도 2초 제한
 *
 * 역할: - AWS Secrets Manager에서 DB 인증 정보 조회 - Terraform에서 전달한 DB_SECRET_ARN 환경변수
 * 사용 - DB 사용자명 및 비밀번호 추출 - DatabaseCredentials 객체 생성 - 인증 정보 캐싱 및 갱신 - Secrets
 * Manager Client 재사용
 *
 * 보안 정책: - DB 인증 정보 하드코딩 금지 - AWS Access Key 및 Secret Key 하드코딩 금지 - Secret 원문 및
 * 비밀번호 로그 출력 금지 - Lambda Execution Role 기반 AWS 인증 사용
 *
 * 사용 대상: - search_flights - get_seat_availability - process_reservation -
 * handle_payment
 */
public final class SecretProvider {

    // ========================================================
    // 1. 환경변수 및 인증 정보 캐시 설정
    // ========================================================
    // Terraform에서 전달하는 Secrets Manager ARN 환경변수명
    private static final String SECRET_ARN_ENV = "DB_SECRET_ARN";

    // DB 인증 정보 캐시 유효 시간: 5분
    private static final long CACHE_TTL_NANOS
            = Duration.ofMinutes(5).toNanos();

    // Secrets Manager 전체 API 호출 제한 시간
    private static final Duration API_CALL_TIMEOUT
            = Duration.ofSeconds(3);

    // Secrets Manager 개별 API 호출 시도 제한 시간
    private static final Duration API_CALL_ATTEMPT_TIMEOUT
            = Duration.ofSeconds(2);

    // ========================================================
    // 2. SDK Client 및 인증 정보 캐시
    // ========================================================
    // Lambda 실행 환경 내에서 재사용할 Secrets Manager Client
    private static SecretsManagerClient secretsManagerClient;

    // 현재 캐싱된 DB 인증 정보
    private static DatabaseCredentials cachedCredentials;

    // 현재 캐싱된 Secret ARN
    private static String cachedSecretArn;

    // DB 인증 정보를 마지막으로 조회한 시각
    private static long cachedAtNanos;

    /**
     * 유틸리티 클래스의 인스턴스 생성 방지
     *
     * 모든 기능을 static 메서드로 제공한다.
     */
    private SecretProvider() {
    }

    /**
     * DB 인증 정보 조회
     *
     * 캐시가 유효하면 기존 인증 정보를 반환하고, 캐시가 없거나 만료되면 Secrets Manager에서 다시 조회한다.
     *
     * synchronized를 사용하여 동시에 여러 요청이 들어와도 인증 정보 조회 및 캐시 갱신이 중복되지 않도록 한다.
     *
     * @return DB 사용자명과 비밀번호를 포함한 인증 정보 객체
     * @throws IllegalStateException 인증 정보 조회 또는 설정 오류
     */
    public static synchronized DatabaseCredentials getDatabaseCredentials() {

        // Terraform 환경변수에서 Secret ARN 조회
        String secretArn = getSecretArn();

        // 현재 경과 시간 측정용 시각
        long now = System.nanoTime();

        // ====================================================
        // 1. 기존 인증 정보 캐시 확인
        // ====================================================
        // 캐시가 존재하고 Secret ARN이 동일하며
        // 캐시 유효 시간이 지나지 않은 경우 기존 인증 정보 반환
        if (cachedCredentials != null
                && secretArn.equals(cachedSecretArn)
                && now - cachedAtNanos < CACHE_TTL_NANOS) {

            return cachedCredentials;
        }

        // ====================================================
        // 2. Secrets Manager 인증 정보 조회
        // ====================================================
        DatabaseCredentials credentials
                = fetchDatabaseCredentials(secretArn);

        // ====================================================
        // 3. 인증 정보 캐시 갱신
        // ====================================================
        // 인증 정보 조회가 성공한 경우에만 캐시 갱신
        cachedCredentials = credentials;

        // 조회에 사용한 Secret ARN 저장
        cachedSecretArn = secretArn;

        // 인증 정보 조회 완료 시각 저장
        cachedAtNanos = System.nanoTime();

        return cachedCredentials;
    }

    /**
     * DB_SECRET_ARN 환경변수 조회
     *
     * Lambda별 DB 계정 및 Secret ARN은 Terraform에서 설정한다.
     *
     * @return Secrets Manager Secret ARN
     * @throws IllegalStateException 환경변수가 누락된 경우
     */
    private static String getSecretArn() {

        String secretArn = System.getenv(SECRET_ARN_ENV);

        // 환경변수 누락 및 공백 검증
        if (secretArn == null || secretArn.isBlank()) {

            throw new IllegalStateException(
                    "DB_SECRET_ARN environment variable is missing."
            );
        }

        return secretArn;
    }

    /**
     * Secrets Manager Client 조회 및 초기화
     *
     * 최초 인증 정보 조회 시 Client를 생성하고, 이후 동일한 Lambda 실행 환경에서 재사용한다.
     *
     * AWS 인증 정보와 Region은 SDK 기본 탐색 방식을 사용한다.
     *
     * @return Secrets Manager Client
     */
    private static SecretsManagerClient getClient() {

        // 최초 호출인 경우에만 Client 생성
        if (secretsManagerClient == null) {

            secretsManagerClient = SecretsManagerClient.builder()
                    // API 호출 및 재시도에 대한 제한 시간 설정
                    .overrideConfiguration(config -> config
                            // 전체 API 호출 및 재시도 시간 제한
                            .apiCallTimeout(API_CALL_TIMEOUT)
                            // 개별 API 호출 시도 시간 제한
                            .apiCallAttemptTimeout(API_CALL_ATTEMPT_TIMEOUT)
                    )
                    // Lambda Execution Role 및 기본 Region 설정 사용
                    .build();
        }

        return secretsManagerClient;
    }

    /**
     * AWS Secrets Manager에서 DB 인증 정보 조회
     *
     * 현재 활성 상태인 AWSCURRENT 버전의 Secret을 조회한다.
     *
     * @param secretArn 조회 대상 Secret ARN
     * @return DB 인증 정보 객체
     * @throws IllegalStateException Secret 조회 또는 변환 실패
     */
    private static DatabaseCredentials fetchDatabaseCredentials(
            String secretArn) {

        String secretString;

        try {

            // Secrets Manager 조회 요청 생성
            GetSecretValueRequest request
                    = GetSecretValueRequest.builder()
                            // Terraform에서 전달한 Secret ARN 사용
                            .secretId(secretArn)
                            // 현재 활성화된 Secret 버전 조회
                            .versionStage("AWSCURRENT")
                            .build();

            // Secrets Manager API 호출
            GetSecretValueResponse response
                    = getClient().getSecretValue(request);

            // Secrets Manager에서 반환한 JSON 문자열 추출
            secretString = response.secretString();

        } catch (SdkException e) {

            // Secret 조회 실패 시 원인 예외를 보존한다.
            // Secret 원문 및 인증 정보는 직접 출력하지 않는다.
            throw new IllegalStateException(
                    "Failed to retrieve database credentials.",
                    e
            );
        }

        // Secret 문자열 누락 검증
        // 현재 프로젝트에서는 JSON 기반 SecretString만 사용한다.
        if (secretString == null || secretString.isBlank()) {

            throw new IllegalStateException(
                    "Database secret string is missing."
            );
        }

        // 조회한 Secret JSON을 DB 인증 정보 객체로 변환
        return parseCredentials(secretString);
    }

    /**
     * Secrets Manager JSON 문자열 분석
     *
     * username과 password만 추출한다. host, port, engine, dbname 등의 추가 필드는 사용하지 않는다.
     *
     * DB 접속 주소와 포트는 Terraform 환경변수를 사용한다.
     *
     * @param secretString Secrets Manager JSON 문자열
     * @return DB 인증 정보 객체
     */
    private static DatabaseCredentials parseCredentials(
            String secretString) {

        try {

            // 공통 JsonUtils를 이용하여 Secret JSON 분석
            JsonNode secretNode
                    = JsonUtils.fromJson(secretString, JsonNode.class);

            // 정상적인 JSON 객체인지 확인
            if (secretNode == null || !secretNode.isObject()) {

                throw new IllegalArgumentException(
                        "Database secret must be a JSON object."
                );
            }

            // DB 사용자명 추출
            JsonNode usernameNode = secretNode.get("username");

            // DB 비밀번호 추출
            JsonNode passwordNode = secretNode.get("password");

            // 사용자명 필드 존재 여부 및 자료형 확인
            if (usernameNode == null || !usernameNode.isTextual()) {

                throw new IllegalArgumentException(
                        "Database username is missing or invalid."
                );
            }

            // 비밀번호 필드 존재 여부 및 자료형 확인
            if (passwordNode == null || !passwordNode.isTextual()) {

                throw new IllegalArgumentException(
                        "Database password is missing or invalid."
                );
            }

            // 인증 정보를 불변 DTO 객체로 생성
            // NULL 및 공백 검증은 DatabaseCredentials에서 수행한다.
            return new DatabaseCredentials(
                    usernameNode.asText(),
                    passwordNode.asText()
            );

        } catch (IllegalArgumentException e) {

            // JSON 파싱 예외에 Secret 원문이 포함될 수 있으므로
            // 민감한 원인 예외를 외부로 전달하지 않는다.
            throw new IllegalStateException(
                    "Database secret has an invalid credential format."
            );
        }
    }

    /**
     * DB 인증 정보 캐시 초기화
     *
     * Secret Rotation 또는 DB 인증 실패 시 사용한다.
     *
     * 다음 getDatabaseCredentials() 호출에서 Secrets Manager의 최신 인증 정보를 다시 조회한다.
     *
     * SDK Client는 초기화하지 않고 기존 객체를 재사용한다.
     */
    public static synchronized void invalidateCache() {

        // 기존 인증 정보 제거
        cachedCredentials = null;

        // 기존 Secret ARN 제거
        cachedSecretArn = null;

        // 캐시 조회 시각 초기화
        cachedAtNanos = 0L;
    }
}
