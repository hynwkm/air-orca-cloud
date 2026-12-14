/* Cognito 인증 정보를 추출하는 과정에서 발생하는 오류를 일반적인 입력값 오류나 내부 시스템 오류와 구분하기 위한 공통 예외 클래스 */

package com.airorca.common.exception;

/**
 * ============================================================
 * Air Orca - Common Authentication Exception
 * ============================================================
 *
 * 역할:
 * - Cognito 인증 정보 관련 오류를 구분하기 위한 공통 예외
 * - API Gateway 인증 정보 누락 처리
 * - Cognito Authorizer Claims 누락 처리
 * - Cognito 사용자 식별자(sub) 누락 처리
 *
 * 예외 처리 정책:
 * - RuntimeException을 상속하는 Unchecked Exception으로 구현
 * - 개별 Lambda Handler에서 예외를 처리
 * - HTTP 상태 코드 및 응답 객체는 직접 생성하지 않음
 * - 인증 토큰, 비밀번호 등 민감한 정보는 메시지에 포함하지 않음
 *
 * 사용 대상:
 * - AuthUtils
 * - get_seat_availability (인증이 적용된 경우)
 * - handle_payment
 */
public final class AuthenticationException extends RuntimeException {

    /**
     * Java 객체 직렬화 버전 식별자
     *
     * RuntimeException은 Serializable을 구현하고 있으므로
     * 클래스의 직렬화 버전을 명시적으로 관리한다.
     */
    private static final long serialVersionUID = 1L;


    /**
     * 인증 오류 메시지를 전달하는 생성자
     *
     * 사용 예:
     * throw new AuthenticationException(
     *     "Cognito user identifier is missing."
     * );
     *
     * @param message 인증 오류 메시지
     */
    public AuthenticationException(String message) {

        // 상위 RuntimeException 클래스에 오류 메시지 전달
        super(message);
    }


    /**
     * 인증 오류 메시지와 원인 예외를 함께 전달하는 생성자
     *
     * 다른 예외를 인증 관련 예외로 변환해야 하는 경우 사용한다.
     *
     * @param message 인증 오류 메시지
     * @param cause 최초 발생한 원인 예외
     */
    public AuthenticationException(
            String message,
            Throwable cause) {

        // 오류 메시지와 기존 예외 정보를 함께 보존
        super(message, cause);
    }
}