/* API Gateway의 Cognito Authorizer가 검증한 인증 정보에서 사용자의 고유 식별자를 추출하는 클래스 */

package com.airorca.common;

import com.airorca.common.exception.AuthenticationException;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;

import java.util.Map;

/**
 * ============================================================
 * Air Orca - Common Authentication Utility
 * ============================================================
 *
 * 역할:
 * - API Gateway에서 전달한 Cognito 인증 정보 조회
 * - Cognito Authorizer Claims에서 사용자 식별자(sub) 추출
 * - 인증 정보 누락 및 잘못된 인증 데이터 검증
 * - 인증 관련 오류 발생 시 AuthenticationException 발생
 *
 * 보안 정책:
 * - API Gateway에서 검증한 인증 정보만 사용
 * - HTTP 요청 Body의 사용자 식별자는 신뢰하지 않음
 * - JWT 토큰을 직접 해석하거나 검증하지 않음
 * - 로그인 비밀번호는 조회하거나 전달하지 않음
 * - 인증 토큰 및 개인정보 로그 출력 금지
 *
 * 사용 대상:
 * - get_seat_availability (Cognito 인증 적용 시)
 * - handle_payment
 *
 * 사용하지 않는 대상:
 * - search_flights: 공개 항공편 검색 API
 * - create_reservation: 내부 Lambda 직접 호출
 * - process_reservation: SQS Worker
 */
public final class AuthUtils {

    // ========================================================
    // 1. Cognito 인증 정보 관련 상수
    // ========================================================

    // API Gateway Authorizer의 Claims 객체 키
    private static final String CLAIMS_KEY = "claims";

    // Cognito 사용자 고유 식별자 키
    private static final String SUB_KEY = "sub";


    /**
     * 유틸리티 클래스의 인스턴스 생성 방지
     *
     * 모든 인증 정보 추출 기능은 static 메서드로 제공한다.
     */
    private AuthUtils() {
    }


    /**
     * Cognito 사용자 고유 식별자(sub) 추출
     *
     * API Gateway에서 검증한 Request Context의
     * Authorizer Claims를 기반으로 사용자 식별자를 조회한다.
     *
     * 추출된 sub는 다음 용도로 사용한다.
     * - 예약 요청자의 사용자 식별
     * - booking_request의 cognito_sub 저장
     * - reservation의 cognito_sub 저장
     * - 본인 예약 내역 조회 및 소유권 확인
     *
     * @param event API Gateway 요청 이벤트
     * @return Cognito 사용자 고유 식별자
     * @throws AuthenticationException 인증 정보가 누락되거나
     *         올바르지 않은 경우 발생
     */
    public static String getCognitoSub(
            APIGatewayProxyRequestEvent event) {

        // ====================================================
        // 1. API Gateway 요청 이벤트 검증
        // ====================================================

        // 요청 이벤트가 존재하지 않는 경우 인증 오류 발생
        if (event == null) {

            throw new AuthenticationException(
                "API Gateway request event is missing."
            );
        }


        // ====================================================
        // 2. Request Context 조회 및 검증
        // ====================================================

        // API Gateway에서 전달한 요청 컨텍스트 조회
        APIGatewayProxyRequestEvent.ProxyRequestContext
            requestContext = event.getRequestContext();

        // Request Context가 존재하지 않는 경우 인증 오류 발생
        if (requestContext == null) {

            throw new AuthenticationException(
                "API Gateway request context is missing."
            );
        }


        // ====================================================
        // 3. Cognito Authorizer 정보 조회
        // ====================================================

        // API Gateway에서 검증한 Authorizer 정보 조회
        Map<String, Object> authorizer =
            requestContext.getAuthorizer();

        // Authorizer 정보가 누락되거나 비어 있는 경우
        if (authorizer == null || authorizer.isEmpty()) {

            throw new AuthenticationException(
                "Cognito authorizer information is missing."
            );
        }


        // ====================================================
        // 4. Cognito Claims 조회 및 검증
        // ====================================================

        // Authorizer 내부의 Claims 객체 조회
        Object claimsObject = authorizer.get(CLAIMS_KEY);

        // Claims가 Map 형태인지 확인
        // 잘못된 자료형 또는 NULL인 경우 인증 오류 발생
        if (!(claimsObject instanceof Map<?, ?> claims)) {

            throw new AuthenticationException(
                "Cognito claims are missing or invalid."
            );
        }


        // ====================================================
        // 5. Cognito 사용자 식별자(sub) 추출
        // ====================================================

        // Cognito에서 발급한 사용자 고유 식별자 조회
        Object subObject = claims.get(SUB_KEY);

        // sub의 자료형 및 공백 여부 검증
        if (!(subObject instanceof String cognitoSub)
                || cognitoSub.isBlank()) {

            throw new AuthenticationException(
                "Cognito user identifier is missing or invalid."
            );
        }


        // ====================================================
        // 6. Cognito 사용자 식별자 반환
        // ====================================================

        // Cognito에서 검증한 원본 사용자 식별자를 반환한다.
        // 사용자 식별자가 변경되지 않도록 trim() 등을 적용하지 않는다.
        return cognitoSub;
    }
}