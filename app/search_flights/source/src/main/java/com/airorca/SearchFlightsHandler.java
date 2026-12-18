/* API Gateway의 항공편 검색 요청을 검증하고 DB 조회 결과를 공통 HTTP 응답으로 반환하는 클래스 */
package com.airorca;

import java.util.Objects;

import com.airorca.common.ApiResponse;
import com.airorca.dto.FlightSearchRequest;
import com.airorca.dto.FlightSearchResponse;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

/**
 * ============================================================ Air Orca -
 * Search Flights Handler
 * ============================================================
 *
 * 역할: - 공개 GET /flights 요청 수신 - 검색 조건 검증 및 FlightRepository 호출 - Common Layer를
 * 통한 HTTP 성공 및 오류 응답 생성
 *
 * 구현 정책: - Cognito 인증 및 ElastiCache 미사용 - DB 조회와 JSON 직렬화 기능은 각각 Repository와
 * Common Layer에 위임 - 검색 결과가 없는 경우 HTTP 200 및 빈 항공편 목록 반환
 */
public final class SearchFlightsHandler implements
        RequestHandler<APIGatewayProxyRequestEvent, APIGatewayProxyResponseEvent> {

    // ========================================================
    // 1. Repository 의존성 관리
    // ========================================================
    // 항공편 및 좌석 정보 조회를 담당하는 객체
    private final FlightRepository repository;

    /**
     * AWS Lambda 실행 환경에서 사용하는 기본 생성자 실제 DB 연결은 검색 요청을 처리할 때 Repository에서 수행한다.
     */
    public SearchFlightsHandler() {
        this(new FlightRepository());
    }

    /**
     * 테스트용 Repository를 전달받는 생성자 로컬 DB 연결과 고정 시각을 주입한 Repository로 테스트할 수 있다.
     *
     * @param repository 항공편 조회 객체
     */
    SearchFlightsHandler(FlightRepository repository) {
        this.repository = Objects.requireNonNull(repository);
    }

    // ========================================================
    // 2. API Gateway 검색 요청 처리
    // ========================================================
    /**
     * 항공편 검색 Lambda의 진입점 Terraform의
     * com.airorca.SearchFlightsHandler::handleRequest와 일치한다.
     *
     * @param event API Gateway Proxy 요청 이벤트
     * @param context Lambda 실행 정보 및 로그 객체
     * @return API Gateway Proxy HTTP 응답
     */
    @Override
    public APIGatewayProxyResponseEvent handleRequest(
            APIGatewayProxyRequestEvent event, Context context) {

        FlightSearchRequest request;

        // ----------------------------------------------------
        // 2-1. 검색 파라미터 추출 및 유효성 검증
        // ----------------------------------------------------
        try {
            // DTO에서 공항 코드 정규화, 날짜 변환 및 필수값 검증 수행
            // 요청 자체가 null인 경우에도 DTO에서 입력 오류로 처리한다.
            request = FlightSearchRequest.fromQueryParameters(
                    event == null ? null : event.getQueryStringParameters()
            );
        } catch (IllegalArgumentException invalidInput) {
            // 잘못된 입력은 DB에 연결하지 않고 즉시 HTTP 400 반환
            // 사용자가 전달한 원본 입력값은 오류 응답에 포함하지 않는다.
            return ApiResponse.error(
                    400,
                    "INVALID_INPUT",
                    "출발지, 도착지 및 출발일을 확인해 주세요."
            );
        }

        // ----------------------------------------------------
        // 2-2. 항공편 조회 및 HTTP 응답 생성
        // ----------------------------------------------------
        try {
            // Repository가 Common Layer를 통해 RDS Proxy Reader에 연결한다.
            // 좌석 집계, 운임 계산 및 시간대 변환도 Repository에서 수행한다.
            FlightSearchResponse response = repository.findFlights(request);

            // 공통 ApiResponse에서 JSON 직렬화와 CORS 헤더 설정을 수행한다.
            // 조회 결과가 없는 경우에도 {"flights":[]} 형태로 HTTP 200 반환
            return ApiResponse.success(200, response);

        } catch (Exception failure) {
            // DB 연결, SQL 실행, 조회 결과 변환 및 직렬화 오류는
            // 잘못된 사용자 입력과 구분하여 HTTP 500으로 처리한다.
            // SQL, DB 인증 정보 및 원본 예외 메시지는 기록하지 않는다.
            if (context != null && context.getLogger() != null) {
                context.getLogger().log(
                        "Flight search failed: " + failure.getClass().getSimpleName()
                );
            }

            // 기존 GetSeatAvailabilityHandler와 동일한 공통 오류 코드 사용
            return ApiResponse.error(
                    500,
                    "INTERNAL_SERVER_ERROR",
                    "항공편 정보를 조회하지 못했습니다."
            );
        }
    }
}
