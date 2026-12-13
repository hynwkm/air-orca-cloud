/* API Gateway를 통해 호출되는 Lambda의 HTTP 성공 응답과 오류 응답을 공통 형식으로 생성하는 클래스 */

package com.airorca.common;

import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

import java.util.HashMap;
import java.util.Map;

/**
 * ============================================================
 * Air Orca - Common API Response
 * ============================================================
 *
 * 역할:
 * - API Gateway HTTP 성공 응답 생성
 * - API Gateway HTTP 오류 응답 생성
 * - 공통 HTTP 응답 헤더 설정
 * - JsonUtils를 활용한 JSON 응답 Body 생성
 * - Lambda별 API 응답 형식 통일
 *
 * 응답 정책:
 * - 성공 응답에 별도의 data 또는 success 래퍼를 추가하지 않음
 * - 오류 응답은 error.code, error.message 구조 사용
 * - JSON 필드명은 snake_case 사용
 * - NULL 필드 및 빈 배열 유지
 * - 내부 시스템 오류 및 인증 정보 노출 금지
 *
 * 사용 대상:
 * - search_flights
 * - get_seat_availability
 * - handle_payment
 *
 * 사용하지 않는 대상:
 * - create_reservation: Lambda 직접 호출 방식
 * - process_reservation: SQS 메시지 처리 방식
 */
public final class ApiResponse {

    // ========================================================
    // 1. 공통 HTTP 응답 설정
    // ========================================================

    // JSON 응답 형식 및 문자 인코딩
    private static final String CONTENT_TYPE =
        "application/json; charset=UTF-8";

    // 기존 Terraform CORS 정책 적용
    private static final String ALLOWED_ORIGIN = "*";

    // 허용할 HTTP 요청 메서드
    private static final String ALLOWED_METHODS =
        "GET,POST,OPTIONS";

    // 허용할 HTTP 요청 헤더
    private static final String ALLOWED_HEADERS =
        "Content-Type,Authorization";


    /**
     * 유틸리티 클래스의 인스턴스 생성 방지
     *
     * 모든 HTTP 응답 생성 기능은 static 메서드로 제공한다.
     */
    private ApiResponse() {
    }


    /**
     * HTTP 성공 응답 생성
     *
     * 전달받은 데이터를 JsonUtils를 통해 JSON으로 변환한다.
     *
     * 별도의 data 또는 success 래퍼를 추가하지 않으며,
     * 개별 Lambda에서 정의한 응답 구조를 그대로 반환한다.
     *
     * 사용 예:
     * ApiResponse.success(200, response);
     * ApiResponse.success(202, response);
     *
     * @param statusCode HTTP 성공 상태 코드
     * @param data JSON으로 변환할 응답 데이터
     * @return API Gateway HTTP 성공 응답
     */
    public static APIGatewayProxyResponseEvent success(
            int statusCode,
            Object data) {

        // HTTP 성공 상태 코드 범위 검증
        if (statusCode < 200 || statusCode >= 300) {

            throw new IllegalArgumentException(
                "Success status code must be between 200 and 299."
            );
        }

        // 공통 HTTP 응답 생성
        return buildResponse(statusCode, data);
    }


    /**
     * HTTP 오류 응답 생성
     *
     * 오류 응답은 다음 공통 구조를 사용한다.
     *
     * {
     *     "error": {
     *         "code": "INVALID_INPUT",
     *         "message": "잘못된 요청입니다."
     *     }
     * }
     *
     * HTTP 상태 코드와 업무 오류 코드는 개별 Lambda에서 결정한다.
     *
     * @param statusCode HTTP 오류 상태 코드
     * @param errorCode 서비스 내부 오류 식별 코드
     * @param message 사용자에게 전달할 오류 메시지
     * @return API Gateway HTTP 오류 응답
     */
    public static APIGatewayProxyResponseEvent error(
            int statusCode,
            String errorCode,
            String message) {

        // ====================================================
        // 1. 오류 응답 매개변수 검증
        // ====================================================

        // HTTP 오류 상태 코드 범위 검증
        if (statusCode < 400 || statusCode >= 600) {

            throw new IllegalArgumentException(
                "Error status code must be between 400 and 599."
            );
        }

        // 서비스 오류 코드 누락 검증
        if (errorCode == null || errorCode.isBlank()) {

            throw new IllegalArgumentException(
                "Error code must not be blank."
            );
        }

        // 사용자 오류 메시지 누락 검증
        if (message == null || message.isBlank()) {

            throw new IllegalArgumentException(
                "Error message must not be blank."
            );
        }


        // ====================================================
        // 2. 내부 오류 데이터 생성
        // ====================================================

        Map<String, String> errorDetails = new HashMap<>();

        // 서비스 내부 오류 식별 코드
        errorDetails.put("code", errorCode);

        // 사용자에게 전달할 오류 메시지
        // SQL 오류, 비밀번호, Stack Trace 등은 전달하지 않는다.
        errorDetails.put("message", message);


        // ====================================================
        // 3. 최종 오류 응답 구조 생성
        // ====================================================

        Map<String, Object> responseBody = new HashMap<>();

        // 공통 error 객체 구성
        responseBody.put("error", errorDetails);


        // ====================================================
        // 4. 공통 HTTP 응답 반환
        // ====================================================

        return buildResponse(statusCode, responseBody);
    }


    /**
     * 공통 API Gateway 응답 객체 생성
     *
     * 성공 응답과 오류 응답에서 공통으로 사용한다.
     *
     * @param statusCode HTTP 응답 상태 코드
     * @param data JSON으로 변환할 응답 데이터
     * @return API Gateway Proxy 응답 객체
     */
    private static APIGatewayProxyResponseEvent buildResponse(
            int statusCode,
            Object data) {

        // API Gateway 응답 객체 생성
        APIGatewayProxyResponseEvent response =
            new APIGatewayProxyResponseEvent();


        // ====================================================
        // 1. HTTP 상태 코드 설정
        // ====================================================

        response.setStatusCode(statusCode);


        // ====================================================
        // 2. HTTP 응답 헤더 설정
        // ====================================================

        response.setHeaders(createHeaders());


        // ====================================================
        // 3. HTTP 응답 Body 설정
        // ====================================================

        // HTTP 204 및 205는 응답 본문을 포함하지 않는다.
        if (statusCode == 204 || statusCode == 205) {

            response.setBody("");

        } else {

            // Java 객체를 JSON 문자열로 변환
            // NULL 필드 및 빈 배열은 JsonUtils 설정에 따라 유지
            response.setBody(JsonUtils.toJson(data));
        }


        // ====================================================
        // 4. Base64 Encoding 설정
        // ====================================================

        // 현재 API 응답은 바이너리가 아닌 JSON 문자열이므로
        // Base64 인코딩을 사용하지 않는다.
        response.setIsBase64Encoded(false);


        // 완성된 API Gateway 응답 반환
        return response;
    }


    /**
     * 공통 HTTP 응답 헤더 생성
     *
     * JSON 응답 형식과 CORS 관련 헤더를 설정한다.
     * 각 응답마다 새로운 Map을 생성하여 헤더가 공유되지 않도록 한다.
     *
     * @return HTTP 응답 헤더
     */
    private static Map<String, String> createHeaders() {

        Map<String, String> headers = new HashMap<>();


        // ====================================================
        // 1. JSON 응답 헤더
        // ====================================================

        // JSON 응답 형식 및 UTF-8 인코딩
        headers.put("Content-Type", CONTENT_TYPE);


        // ====================================================
        // 2. CORS 응답 헤더
        // ====================================================

        // 기존 Terraform 정책에 따라 모든 Origin 허용
        headers.put(
            "Access-Control-Allow-Origin",
            ALLOWED_ORIGIN
        );

        // 프로젝트에서 사용하는 HTTP 메서드 허용
        headers.put(
            "Access-Control-Allow-Methods",
            ALLOWED_METHODS
        );

        // JSON 요청 및 Cognito Authorization 헤더 허용
        headers.put(
            "Access-Control-Allow-Headers",
            ALLOWED_HEADERS
        );


        return headers;
    }
}