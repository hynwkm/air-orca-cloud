/* 예약 접수 Lambda를 호출하고 SQS 전송 결과를 확인하는 클래스 */
package com.airorca;

import com.airorca.common.JsonUtils;
import com.airorca.common.dto.ReservationRequest;
import software.amazon.awssdk.core.SdkBytes;
import software.amazon.awssdk.retries.StandardRetryStrategy;
import software.amazon.awssdk.services.lambda.LambdaClient;
import software.amazon.awssdk.services.lambda.model.InvocationType;
import software.amazon.awssdk.services.lambda.model.InvokeRequest;
import software.amazon.awssdk.services.lambda.model.InvokeResponse;

import java.time.Duration;
import java.util.Map;
import java.util.function.Function;

// DB 커밋 이후 Create Reservation의 SQS 접수 결과까지만 기다린다.
/**
 * ============================================================
 * Air Orca - Reservation Invoker
 * ============================================================
 *
 * 역할
 * - CREATE_RESERVATION_FUNCTION_NAME에 지정된 함수로 예약 정보를 전송한다.
 * - 응답의 요청 ID, ACCEPTED 상태, SQS 메시지 ID를 확인한다.
 *
 * 구현 정책
 * - 호출 결과가 불확실하면 false를 반환해 결제 Lambda가 재시도를 안내하도록 한다.
 */
final class ReservationInvoker {
    // ========================================================
    // 1. 호출 대상과 호출 방식 설정
    // ========================================================

    private static LambdaClient client;

    private final String functionName;
    private final Function<InvokeRequest, InvokeResponse> invoke;

    ReservationInvoker() {
        this(System.getenv("CREATE_RESERVATION_FUNCTION_NAME"), request -> client().invoke(request));
    }

    ReservationInvoker(String functionName, Function<InvokeRequest, InvokeResponse> invoke) {
        this.functionName = functionName;
        this.invoke = invoke;
    }

    // ========================================================
    // 2. AWS Lambda 클라이언트 초기화와 재사용
    // ========================================================

    // 결과 조회와 결제 거절에는 SDK 초기화가 필요 없다. 첫 호출 이후에는 클라이언트를 재사용한다.
    private static synchronized LambdaClient client() {
        if (client == null) {
            client = LambdaClient.builder().overrideConfiguration(config -> config
                    // 대상 함수의 제한 시간은 10초다. 응답 유실 시 같은 요청 ID로 재접수한다.
                    .apiCallTimeout(Duration.ofSeconds(13))
                    .retryStrategy(StandardRetryStrategy.builder().maxAttempts(1).build())).build();
        }
        return client;
    }

    // ========================================================
    // 3. 예약 접수 Lambda 동기 호출과 응답 검증
    // ========================================================

    boolean submit(ReservationRequest request) {
        if (functionName == null || functionName.isBlank()) {
            return false;
        }

        try {
            // REQUEST_RESPONSE는 예약 접수 Lambda가 SQS 전송 결과를 돌려줄 때까지 기다린다.
            // 토큰과 결제 정보는 제외하고 공통 예약 요청 JSON만 UTF-8로 전달한다.
            var response = invoke.apply(
                    InvokeRequest.builder().functionName(functionName).invocationType(InvocationType.REQUEST_RESPONSE)
                            .payload(SdkBytes.fromUtf8String(JsonUtils.toJson(request))).build());
            if (response == null || !Integer.valueOf(200).equals(response.statusCode())
                    || response.functionError() != null || response.payload() == null) {
                return false;
            }

            // Lambda 호출이 성공해도 동일 요청의 SQS 메시지 ID가 있어야 접수로 인정한다.
            var receipt = JsonUtils.fromJson(response.payload().asUtf8String(), Map.class);
            return receipt != null && !receipt.containsKey("error")
                    && request.requestId().equals(receipt.get("request_id")) && "ACCEPTED".equals(receipt.get("status"))
                    && receipt.get("message_id") instanceof String messageId && !messageId.isBlank();
        } catch (RuntimeException failure) {
            // 통신 오류와 손상된 응답은 접수 미확인으로 처리하고 원문은 노출하지 않는다.
            return false;
        }
    }
}
