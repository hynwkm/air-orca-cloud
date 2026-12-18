/* ApiResponse.java의 HTTP 상태 코드, 성공·오류 응답 구조, CORS 헤더, JSON 변환 및 Base64 설정이 정상적으로 동작하는지 검증 */
package com.airorca.common;

import java.util.List;
import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;
import com.fasterxml.jackson.databind.JsonNode;

/**
 * ============================================================ Air Orca -
 * Common API Response Unit Test
 * ============================================================
 *
 * 테스트 목적: - HTTP 성공 및 오류 상태 코드 검증 - 성공 응답의 JSON 데이터 구조 검증 - 공통 오류 응답 형식 검증 -
 * Content-Type 및 CORS 헤더 검증 - Base64 Encoding 설정 검증 - 잘못된 응답 매개변수에 대한 예외 처리 검증
 *
 * 실제 API Gateway 또는 AWS 서비스에 연결하지 않는다.
 */
class ApiResponseTest {

    // ========================================================
    // 1. 테스트용 응답 DTO
    // ========================================================
    /**
     * 항공편 응답의 JSON 필드명 변환 검증용 DTO
     */
    public record FlightTestDto(
            long flightId,
            int availableSeats,
            Long minFareKrw
            ) {

    }

    // ========================================================
    // 2. HTTP 성공 응답 테스트
    // ========================================================
    /**
     * 정상적인 HTTP 200 응답이 생성되는지 검증한다.
     */
    @Test
    @DisplayName("HTTP 200 성공 응답 생성")
    void shouldCreateSuccessResponse() {

        // 테스트용 항공편 데이터 생성
        FlightTestDto flight = new FlightTestDto(
                1001L,
                120,
                75000L
        );

        // 항공편 조회 성공 응답 생성
        APIGatewayProxyResponseEvent response
                = ApiResponse.success(200, flight);

        // HTTP 상태 코드 확인
        assertEquals(200, response.getStatusCode());

        // 응답 Body를 JSON 객체로 변환
        JsonNode body = JsonUtils.fromJson(
                response.getBody(),
                JsonNode.class
        );

        // 응답 데이터 및 snake_case 변환 확인
        assertEquals(1001L, body.get("flight_id").asLong());
        assertEquals(120, body.get("available_seats").asInt());
        assertEquals(75000L, body.get("min_fare_krw").asLong());
    }

    /**
     * 예약 요청 접수 시 HTTP 202 응답이 정상적으로 생성되는지 검증한다.
     */
    @Test
    @DisplayName("HTTP 202 예약 요청 접수 응답 생성")
    void shouldCreateAcceptedResponse() {

        // 예약 접수 응답 데이터 구성
        Map<String, Object> data = Map.of(
                "request_id", "test-request-001",
                "status", "PENDING",
                "confirmation_token", "test-confirmation-token"
        );

        APIGatewayProxyResponseEvent response
                = ApiResponse.success(202, data);

        assertEquals(202, response.getStatusCode());

        JsonNode body = JsonUtils.fromJson(
                response.getBody(),
                JsonNode.class
        );

        // 예약 요청 접수 상태 및 조회 토큰 확인
        assertEquals(
                "test-request-001",
                body.get("request_id").asText()
        );

        assertEquals(
                "PENDING",
                body.get("status").asText()
        );

        assertEquals(
                "test-confirmation-token",
                body.get("confirmation_token").asText()
        );
    }

    // ========================================================
    // 3. 성공 응답 래퍼 미사용 테스트
    // ========================================================
    /**
     * 성공 응답에 별도의 data 또는 success 필드가 추가되지 않는지 검증한다.
     */
    @Test
    @DisplayName("성공 응답에 불필요한 래퍼 미사용")
    void shouldNotWrapSuccessResponse() {

        Map<String, Object> data = Map.of(
                "flights",
                List.of()
        );

        APIGatewayProxyResponseEvent response
                = ApiResponse.success(200, data);

        JsonNode body = JsonUtils.fromJson(
                response.getBody(),
                JsonNode.class
        );

        // 원본 응답 구조 유지 확인
        assertTrue(body.has("flights"));

        // 별도의 응답 래퍼가 존재하지 않는지 확인
        assertFalse(body.has("data"));
        assertFalse(body.has("success"));
    }

    // ========================================================
    // 4. NULL 필드 및 빈 배열 유지 테스트
    // ========================================================
    /**
     * 매진된 항공편의 최소 운임처럼 NULL인 필드가 응답에서 제거되지 않는지 검증한다.
     */
    @Test
    @DisplayName("성공 응답의 NULL 필드 유지")
    void shouldPreserveNullFields() {

        FlightTestDto flight = new FlightTestDto(
                1001L,
                0,
                null
        );

        APIGatewayProxyResponseEvent response
                = ApiResponse.success(200, flight);

        JsonNode body = JsonUtils.fromJson(
                response.getBody(),
                JsonNode.class
        );

        assertTrue(body.has("min_fare_krw"));
        assertTrue(body.get("min_fare_krw").isNull());
    }

    /**
     * 조회 결과가 없는 경우 빈 배열이 유지되는지 검증한다.
     */
    @Test
    @DisplayName("성공 응답의 빈 배열 유지")
    void shouldPreserveEmptyArrays() {

        APIGatewayProxyResponseEvent response
                = ApiResponse.success(
                        200,
                        Map.of("flights", List.of())
                );

        JsonNode body = JsonUtils.fromJson(
                response.getBody(),
                JsonNode.class
        );

        assertTrue(body.get("flights").isArray());
        assertEquals(0, body.get("flights").size());
    }

    // ========================================================
    // 5. HTTP 오류 응답 테스트
    // ========================================================
    /**
     * HTTP 400 오류 응답이 공통 error 구조로 생성되는지 검증한다.
     */
    @Test
    @DisplayName("HTTP 400 공통 오류 응답 생성")
    void shouldCreateErrorResponse() {

        APIGatewayProxyResponseEvent response
                = ApiResponse.error(
                        400,
                        "INVALID_INPUT",
                        "잘못된 요청입니다."
                );

        assertEquals(400, response.getStatusCode());

        JsonNode body = JsonUtils.fromJson(
                response.getBody(),
                JsonNode.class
        );

        // 공통 오류 객체 존재 여부 확인
        assertTrue(body.has("error"));

        JsonNode error = body.get("error");

        // 서비스 오류 코드 확인
        assertEquals(
                "INVALID_INPUT",
                error.get("code").asText()
        );

        // 사용자 오류 메시지 확인
        assertEquals(
                "잘못된 요청입니다.",
                error.get("message").asText()
        );

        // 불필요한 최상위 필드가 없는지 확인
        assertEquals(1, body.size());
    }

    /**
     * HTTP 401 인증 오류 응답 생성 여부를 검증한다.
     */
    @Test
    @DisplayName("HTTP 401 인증 오류 응답 생성")
    void shouldCreateUnauthorizedResponse() {

        APIGatewayProxyResponseEvent response
                = ApiResponse.error(
                        401,
                        "UNAUTHORIZED",
                        "로그인이 필요합니다."
                );

        assertEquals(401, response.getStatusCode());
    }

    /**
     * HTTP 409 요청 충돌 응답 생성 여부를 검증한다.
     */
    @Test
    @DisplayName("HTTP 409 요청 해시 충돌 응답 생성")
    void shouldCreateConflictResponse() {

        APIGatewayProxyResponseEvent response
                = ApiResponse.error(
                        409,
                        "REQUEST_HASH_MISMATCH",
                        "기존 예약 요청과 내용이 일치하지 않습니다."
                );

        assertEquals(409, response.getStatusCode());
    }

    /**
     * HTTP 500 내부 서버 오류 응답 생성 여부를 검증한다.
     */
    @Test
    @DisplayName("HTTP 500 내부 서버 오류 응답 생성")
    void shouldCreateInternalServerErrorResponse() {

        APIGatewayProxyResponseEvent response
                = ApiResponse.error(
                        500,
                        "INTERNAL_SERVER_ERROR",
                        "서비스 처리 중 오류가 발생했습니다."
                );

        assertEquals(500, response.getStatusCode());

        JsonNode body = JsonUtils.fromJson(
                response.getBody(),
                JsonNode.class
        );

        assertEquals(
                "INTERNAL_SERVER_ERROR",
                body.get("error").get("code").asText()
        );
    }

    /**
     * HTTP 503 서비스 장애 응답 생성 여부를 검증한다.
     */
    @Test
    @DisplayName("HTTP 503 서비스 장애 응답 생성")
    void shouldCreateServiceUnavailableResponse() {

        APIGatewayProxyResponseEvent response
                = ApiResponse.error(
                        503,
                        "SERVICE_UNAVAILABLE",
                        "서비스를 일시적으로 사용할 수 없습니다."
                );

        assertEquals(503, response.getStatusCode());
    }

    // ========================================================
    // 6. 공통 HTTP 헤더 테스트
    // ========================================================
    /**
     * 성공 응답에 Content-Type 및 CORS 헤더가 정상적으로 설정되는지 검증한다.
     */
    @Test
    @DisplayName("성공 응답의 공통 HTTP 헤더 검증")
    void shouldIncludeHeadersInSuccessResponse() {

        APIGatewayProxyResponseEvent response
                = ApiResponse.success(200, Map.of());

        assertCommonHeaders(response);
    }

    /**
     * 오류 응답에도 성공 응답과 동일한 공통 HTTP 헤더가 설정되는지 검증한다.
     */
    @Test
    @DisplayName("오류 응답의 공통 HTTP 헤더 검증")
    void shouldIncludeHeadersInErrorResponse() {

        APIGatewayProxyResponseEvent response
                = ApiResponse.error(
                        400,
                        "INVALID_INPUT",
                        "잘못된 요청입니다."
                );

        assertCommonHeaders(response);
    }

    /**
     * 각 응답의 HTTP 헤더 Map이 독립적으로 생성되는지 검증하여 응답 간 데이터 공유를 방지한다.
     */
    @Test
    @DisplayName("HTTP 응답 헤더의 독립성 검증")
    void shouldCreateIndependentHeaderMaps() {

        APIGatewayProxyResponseEvent first
                = ApiResponse.success(200, Map.of());

        APIGatewayProxyResponseEvent second
                = ApiResponse.success(200, Map.of());

        assertNotSame(
                first.getHeaders(),
                second.getHeaders()
        );

        // 첫 번째 응답 헤더만 수정
        first.getHeaders().put("X-Test-Header", "test");

        // 두 번째 응답에는 변경사항이 없어야 한다.
        assertFalse(
                second.getHeaders().containsKey("X-Test-Header")
        );
    }

    // ========================================================
    // 7. Base64 Encoding 테스트
    // ========================================================
    /**
     * JSON 응답에는 Base64 Encoding이 적용되지 않는지 검증한다.
     */
    @Test
    @DisplayName("Base64 Encoding 비활성화 검증")
    void shouldDisableBase64Encoding() {

        APIGatewayProxyResponseEvent successResponse
                = ApiResponse.success(200, Map.of());

        APIGatewayProxyResponseEvent errorResponse
                = ApiResponse.error(
                        400,
                        "INVALID_INPUT",
                        "잘못된 요청입니다."
                );

        assertEquals(
                Boolean.FALSE,
                successResponse.getIsBase64Encoded()
        );

        assertEquals(
                Boolean.FALSE,
                errorResponse.getIsBase64Encoded()
        );
    }

    // ========================================================
    // 8. 응답 본문 미사용 상태 코드 테스트
    // ========================================================
    /**
     * HTTP 204 및 205 응답에는 Body가 포함되지 않는지 검증한다.
     */
    @Test
    @DisplayName("HTTP 204 및 205 빈 응답 본문 검증")
    void shouldReturnEmptyBodyForNoContentResponses() {

        APIGatewayProxyResponseEvent response204
                = ApiResponse.success(
                        204,
                        Map.of("status", "SUCCESS")
                );

        APIGatewayProxyResponseEvent response205
                = ApiResponse.success(
                        205,
                        Map.of("status", "SUCCESS")
                );

        assertEquals(204, response204.getStatusCode());
        assertEquals("", response204.getBody());

        assertEquals(205, response205.getStatusCode());
        assertEquals("", response205.getBody());
    }

    // ========================================================
    // 9. 잘못된 매개변수 테스트
    // ========================================================
    /**
     * 2xx 범위가 아닌 상태 코드를 success()에 전달하면 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("잘못된 성공 상태 코드 입력 거부")
    void shouldRejectInvalidSuccessStatusCode() {

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.success(199, Map.of())
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.success(400, Map.of())
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.success(500, Map.of())
        );
    }

    /**
     * 4xx 및 5xx 범위가 아닌 상태 코드를 error()에 전달하면 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("잘못된 오류 상태 코드 입력 거부")
    void shouldRejectInvalidErrorStatusCode() {

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.error(200, "ERROR", "오류")
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.error(399, "ERROR", "오류")
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.error(600, "ERROR", "오류")
        );
    }

    /**
     * 오류 코드가 NULL 또는 공백인 경우 거부한다.
     */
    @Test
    @DisplayName("잘못된 오류 코드 입력 거부")
    void shouldRejectInvalidErrorCode() {

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.error(400, null, "오류")
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.error(400, "   ", "오류")
        );
    }

    /**
     * 오류 메시지가 NULL 또는 공백인 경우 거부한다.
     */
    @Test
    @DisplayName("잘못된 오류 메시지 입력 거부")
    void shouldRejectInvalidErrorMessage() {

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.error(400, "ERROR", null)
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> ApiResponse.error(400, "ERROR", "   ")
        );
    }

    // ========================================================
    // 10. 공통 테스트 보조 메서드
    // ========================================================
    /**
     * HTTP 응답에 공통 헤더가 정상적으로 포함되어 있는지 검증한다.
     *
     * @param response 검증 대상 API Gateway 응답
     */
    private void assertCommonHeaders(
            APIGatewayProxyResponseEvent response) {

        Map<String, String> headers = response.getHeaders();

        assertNotNull(headers);

        // JSON 형식 및 UTF-8 인코딩 확인
        assertEquals(
                "application/json; charset=UTF-8",
                headers.get("Content-Type")
        );

        // CORS Origin 설정 확인
        assertEquals(
                "*",
                headers.get("Access-Control-Allow-Origin")
        );

        // 허용 HTTP 메서드 확인
        assertEquals(
                "GET,POST,OPTIONS",
                headers.get("Access-Control-Allow-Methods")
        );

        // 허용 HTTP 요청 헤더 확인
        assertEquals(
                "Content-Type,Authorization",
                headers.get("Access-Control-Allow-Headers")
        );
    }
}
