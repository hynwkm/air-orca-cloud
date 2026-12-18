/* AuthUtils.java에서 API Gateway의 Cognito Authorizer Claims를 정상적으로 처리하고 sub를 추출하는지 검증 */
 /* 인증 정보 누락 및 잘못된 자료형에 대한 AuthenticationException 발생 여부도 확인 */
package com.airorca.common;

import java.util.HashMap;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import com.airorca.common.exception.AuthenticationException;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;

/**
 * ============================================================ Air Orca -
 * Common Authentication Utility Unit Test
 * ============================================================
 *
 * 테스트 목적: - Cognito 사용자 식별자(sub) 추출 검증 - API Gateway Request Context 처리 검증 -
 * Authorizer Claims 처리 검증 - 인증 정보 누락 시 예외 발생 검증 - 잘못된 인증 정보 자료형에 대한 예외 처리 검증 -
 * HTTP 요청 Body의 사용자 식별자를 신뢰하지 않는지 검증
 *
 * 실제 Cognito 또는 API Gateway에 연결하지 않는다. 테스트용 API Gateway 이벤트를 직접 생성하여 검증한다.
 */
class AuthUtilsTest {

    // ========================================================
    // 1. 테스트용 Cognito 사용자 정보
    // ========================================================
    private static final String TEST_COGNITO_SUB
            = "550e8400-e29b-41d4-a716-446655440000";

    // ========================================================
    // 2. 정상 Cognito 인증 정보 테스트
    // ========================================================
    /**
     * 정상적인 Cognito Authorizer Claims에서 사용자 식별자를 추출하는지 검증한다.
     */
    @Test
    @DisplayName("정상 Cognito sub 추출")
    void shouldExtractCognitoSub() {

        // 테스트용 Cognito Claims 생성
        Map<String, Object> claims = Map.of(
                "sub", TEST_COGNITO_SUB
        );

        // API Gateway 요청 이벤트 생성
        APIGatewayProxyRequestEvent event
                = createEventWithClaims(claims);

        // Cognito 사용자 식별자 추출
        String result = AuthUtils.getCognitoSub(event);

        // 원본 사용자 식별자와 일치하는지 확인
        assertEquals(TEST_COGNITO_SUB, result);
    }

    /**
     * 이메일 및 회원 이름 등 다른 Claims가 존재하더라도 예약 소유자 식별에는 sub만 사용하는지 검증한다.
     */
    @Test
    @DisplayName("다른 Cognito Claims와 관계없이 sub 추출")
    void shouldExtractOnlyCognitoSub() {

        Map<String, Object> claims = Map.of(
                "sub", TEST_COGNITO_SUB,
                "email", "test@example.com",
                "name", "테스트 사용자",
                "cognito:username", "test-user"
        );

        APIGatewayProxyRequestEvent event
                = createEventWithClaims(claims);

        assertEquals(
                TEST_COGNITO_SUB,
                AuthUtils.getCognitoSub(event)
        );
    }

    // ========================================================
    // 3. API Gateway Event 누락 테스트
    // ========================================================
    /**
     * API Gateway 요청 이벤트가 NULL인 경우 인증 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("NULL API Gateway 이벤트 거부")
    void shouldRejectNullEvent() {

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(null)
        );
    }

    // ========================================================
    // 4. Request Context 누락 테스트
    // ========================================================
    /**
     * 요청 이벤트에 Request Context가 존재하지 않는 경우 인증 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("Request Context 누락 거부")
    void shouldRejectMissingRequestContext() {

        APIGatewayProxyRequestEvent event
                = new APIGatewayProxyRequestEvent();

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    // ========================================================
    // 5. Authorizer 정보 누락 테스트
    // ========================================================
    /**
     * Request Context는 존재하지만 Authorizer 정보가 없는 경우를 검증한다.
     */
    @Test
    @DisplayName("Authorizer 정보 누락 거부")
    void shouldRejectMissingAuthorizer() {

        APIGatewayProxyRequestEvent event
                = new APIGatewayProxyRequestEvent();

        APIGatewayProxyRequestEvent.ProxyRequestContext context
                = new APIGatewayProxyRequestEvent.ProxyRequestContext();

        event.setRequestContext(context);

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    /**
     * Authorizer Map이 비어 있는 경우 인증 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("빈 Authorizer 정보 거부")
    void shouldRejectEmptyAuthorizer() {

        APIGatewayProxyRequestEvent event
                = createEventWithAuthorizer(Map.of());

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    // ========================================================
    // 6. Claims 누락 및 자료형 검증 테스트
    // ========================================================
    /**
     * Authorizer 내부에 Claims 객체가 없는 경우를 검증한다.
     */
    @Test
    @DisplayName("Cognito Claims 누락 거부")
    void shouldRejectMissingClaims() {

        Map<String, Object> authorizer = Map.of(
                "principalId", "test-principal"
        );

        APIGatewayProxyRequestEvent event
                = createEventWithAuthorizer(authorizer);

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    /**
     * Claims 객체가 NULL인 경우를 검증한다.
     */
    @Test
    @DisplayName("NULL Cognito Claims 거부")
    void shouldRejectNullClaims() {

        Map<String, Object> authorizer = new HashMap<>();

        authorizer.put("claims", null);

        APIGatewayProxyRequestEvent event
                = createEventWithAuthorizer(authorizer);

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    /**
     * Claims가 Map이 아닌 문자열 등으로 전달되는 경우 인증 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("잘못된 Cognito Claims 자료형 거부")
    void shouldRejectInvalidClaimsType() {

        Map<String, Object> authorizer = Map.of(
                "claims",
                "invalid-claims"
        );

        APIGatewayProxyRequestEvent event
                = createEventWithAuthorizer(authorizer);

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    // ========================================================
    // 7. Cognito sub 누락 및 자료형 검증 테스트
    // ========================================================
    /**
     * Claims에 Cognito sub가 존재하지 않는 경우를 검증한다.
     */
    @Test
    @DisplayName("Cognito sub 누락 거부")
    void shouldRejectMissingSub() {

        Map<String, Object> claims = Map.of(
                "email",
                "test@example.com"
        );

        APIGatewayProxyRequestEvent event
                = createEventWithClaims(claims);

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    /**
     * Cognito sub 값이 NULL인 경우를 검증한다.
     */
    @Test
    @DisplayName("NULL Cognito sub 거부")
    void shouldRejectNullSub() {

        Map<String, Object> claims = new HashMap<>();

        claims.put("sub", null);

        APIGatewayProxyRequestEvent event
                = createEventWithClaims(claims);

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    /**
     * Cognito sub가 빈 문자열인 경우를 검증한다.
     */
    @Test
    @DisplayName("빈 Cognito sub 거부")
    void shouldRejectEmptySub() {

        APIGatewayProxyRequestEvent event
                = createEventWithClaims(
                        Map.of("sub", "")
                );

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    /**
     * Cognito sub가 공백 문자열인 경우를 검증한다.
     */
    @Test
    @DisplayName("공백 Cognito sub 거부")
    void shouldRejectBlankSub() {

        APIGatewayProxyRequestEvent event
                = createEventWithClaims(
                        Map.of("sub", "   ")
                );

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    /**
     * Cognito sub가 문자열이 아닌 숫자로 전달되는 경우 인증 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("잘못된 Cognito sub 자료형 거부")
    void shouldRejectInvalidSubType() {

        APIGatewayProxyRequestEvent event
                = createEventWithClaims(
                        Map.of("sub", 12345)
                );

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    // ========================================================
    // 8. 사용자 식별자 위조 방지 테스트
    // ========================================================
    /**
     * HTTP 요청 Body에 다른 사용자 식별자가 존재하더라도 Authorizer에서 검증한 sub를 사용하는지 검증한다.
     */
    @Test
    @DisplayName("요청 Body의 사용자 식별자 대신 인증된 sub 사용")
    void shouldIgnoreUserIdentifierFromRequestBody() {

        APIGatewayProxyRequestEvent event
                = createEventWithClaims(
                        Map.of("sub", TEST_COGNITO_SUB)
                );

        // 인증된 사용자와 다른 식별자를 Body에 설정
        event.setBody("""
            {
                "cognito_sub": "different-user-sub"
            }
            """);

        // 요청 Body와 관계없이 Authorizer Claims 사용
        assertEquals(
                TEST_COGNITO_SUB,
                AuthUtils.getCognitoSub(event)
        );
    }

    /**
     * Authorizer 인증 정보 없이 Body에만 사용자 식별자가 존재하는 요청을 거부하는지 검증한다.
     */
    @Test
    @DisplayName("인증 없이 Body에만 존재하는 사용자 식별자 거부")
    void shouldRejectBodyOnlyUserIdentifier() {

        APIGatewayProxyRequestEvent event
                = new APIGatewayProxyRequestEvent();

        event.setBody("""
            {
                "cognito_sub": "unverified-user-sub"
            }
            """);

        assertThrows(
                AuthenticationException.class,
                () -> AuthUtils.getCognitoSub(event)
        );
    }

    // ========================================================
    // 9. AuthenticationException 테스트
    // ========================================================
    /**
     * 공통 인증 예외가 RuntimeException을 상속하는지 검증한다.
     */
    @Test
    @DisplayName("AuthenticationException 상속 구조 검증")
    void shouldExtendRuntimeException() {

        AuthenticationException exception
                = new AuthenticationException(
                        "Authentication failed."
                );

        assertInstanceOf(
                RuntimeException.class,
                exception
        );

        assertEquals(
                "Authentication failed.",
                exception.getMessage()
        );
    }

    /**
     * 인증 예외가 원인 예외를 정상적으로 보존하는지 검증한다.
     */
    @Test
    @DisplayName("AuthenticationException 원인 예외 보존")
    void shouldPreserveExceptionCause() {

        RuntimeException cause
                = new RuntimeException("Test cause");

        AuthenticationException exception
                = new AuthenticationException(
                        "Authentication failed.",
                        cause
                );

        assertSame(cause, exception.getCause());
    }

    // ========================================================
    // 10. 테스트용 API Gateway 이벤트 생성 메서드
    // ========================================================
    /**
     * Cognito Claims가 포함된 API Gateway 요청 생성
     *
     * @param claims 테스트용 Cognito Claims
     * @return API Gateway 요청 이벤트
     */
    private APIGatewayProxyRequestEvent createEventWithClaims(
            Map<String, Object> claims) {

        Map<String, Object> authorizer = new HashMap<>();

        // Authorizer 내부에 Cognito Claims 구성
        authorizer.put("claims", claims);

        return createEventWithAuthorizer(authorizer);
    }

    /**
     * Authorizer 정보가 포함된 API Gateway 요청 생성
     *
     * @param authorizer 테스트용 Authorizer 정보
     * @return API Gateway 요청 이벤트
     */
    private APIGatewayProxyRequestEvent createEventWithAuthorizer(
            Map<String, Object> authorizer) {

        APIGatewayProxyRequestEvent event
                = new APIGatewayProxyRequestEvent();

        APIGatewayProxyRequestEvent.ProxyRequestContext context
                = new APIGatewayProxyRequestEvent.ProxyRequestContext();

        // Request Context에 Authorizer 정보 설정
        context.setAuthorizer(authorizer);

        // API Gateway 요청에 Request Context 설정
        event.setRequestContext(context);

        return event;
    }
}
