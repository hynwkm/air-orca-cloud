package com.airorca;

import static java.nio.charset.StandardCharsets.UTF_8;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Duration;
import java.util.Base64;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.function.Function;

import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;

import com.airorca.common.ApiResponse;
import com.airorca.common.AuthUtils;
import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationApiRequest;
import com.airorca.common.dto.ReservationEvent;
import com.airorca.common.dto.ReservationEvent.EventType;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.exception.AuthenticationException;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

import software.amazon.awssdk.retries.StandardRetryStrategy;
import software.amazon.awssdk.services.secretsmanager.SecretsManagerClient;
import software.amazon.awssdk.services.sqs.SqsClient;
import software.amazon.awssdk.services.sqs.model.SendMessageRequest;
import software.amazon.awssdk.services.sqs.model.SendMessageResponse;

/**
 * ============================================================ Air Orca -
 * Create Reservation Handler
 * ============================================================
 *
 * 역할: - API Gateway 예약 요청 수신 - Cognito 인증 사용자 식별 - 예약 데이터 검증 및 요청 해시 생성 - SQS
 * FIFO에 예약 이벤트 전달
 *
 * 구현 정책: - 접수 단계에서는 좌석을 확정하지 않는다. - 실제 예약 처리는 Process Reservation이 담당한다.
 */
public class CreateReservationHandler implements
        RequestHandler<APIGatewayProxyRequestEvent, APIGatewayProxyResponseEvent> {

    // ========================================================
    // 1. SQS 전송 설정
    // ========================================================
    private final String queueUrl;
    private final SecretKeySpec tokenKey;
    private final Function<SendMessageRequest, SendMessageResponse> sendMessage;

    public CreateReservationHandler() {
        this(
                System.getenv("RESERVATION_QUEUE_URL"),
                loadTokenKey(),
                request -> SqsHolder.CLIENT.sendMessage(request)
        );
    }

    // 테스트에서는 실제 SQS에 접근하지 않고 전송 요청을 확인한다.
    CreateReservationHandler(
            String queueUrl,
            byte[] tokenKey,
            Function<SendMessageRequest, SendMessageResponse> sendMessage) {

        this.queueUrl = queueUrl;
        this.tokenKey = new SecretKeySpec(tokenKey, "HmacSHA256");
        this.sendMessage = sendMessage;
    }

    // 실행 환경마다 한 번만 읽는다. 키를 읽을 수 없으면 임의의 토큰으로 대체하지 않는다.
    private static byte[] loadTokenKey() {
        String arn = System.getenv("TOKEN_KEY_ARN");
        String version = System.getenv("TOKEN_KEY_VERSION");
        if (arn == null || arn.isBlank() || version == null || version.isBlank()) {
            throw new IllegalStateException("Reservation token key is not configured.");
        }
        try (var secrets = SecretsManagerClient.builder()
                .overrideConfiguration(config -> config.apiCallTimeout(Duration.ofSeconds(5)))
                .build()) {
            String key = secrets.getSecretValue(request -> request.secretId(arn)
                    .versionId(version)).secretString();
            if (key == null || key.length() < 32) {
                throw new IllegalStateException("Invalid reservation token key.");
            }
            return key.getBytes(UTF_8);
        }
    }

    // Lambda 실행 환경에서 SQS 클라이언트를 재사용한다.
    private static class SqsHolder {

        private static final SqsClient CLIENT = SqsClient.builder()
                .overrideConfiguration(
                        config -> config.retryStrategy(
                                StandardRetryStrategy.builder()
                                        .maxAttempts(2)
                                        .build()
                        )
                                .apiCallAttemptTimeout(Duration.ofSeconds(2))
                                .apiCallTimeout(Duration.ofSeconds(6))
                )
                .build();
    }

    // ========================================================
    // 2. API Gateway 요청 처리
    // ========================================================
    @Override
    public APIGatewayProxyResponseEvent handleRequest(
            APIGatewayProxyRequestEvent event,
            Context context) {

        String cognitoSub;

        // Cognito Authorizer에서 인증된 사용자 식별자를 가져온다.
        try {
            cognitoSub = AuthUtils.getCognitoSub(event);

        } catch (AuthenticationException invalidAuth) {
            return ApiResponse.error(
                    401,
                    "UNAUTHORIZED",
                    "인증 정보를 확인해 주세요."
            );
        }

        // 요청 Body 확인
        if (event.getBody() == null || event.getBody().isBlank()) {
            return ApiResponse.error(
                    400,
                    "INVALID_INPUT",
                    "예약 요청 정보를 확인해 주세요."
            );
        }

        String body = event.getBody();

        // API Gateway가 Body를 Base64로 전달한 경우 디코딩한다.
        try {
            if (Boolean.TRUE.equals(event.getIsBase64Encoded())) {
                body = new String(
                        Base64.getDecoder().decode(body),
                        UTF_8
                );
            }
        } catch (IllegalArgumentException invalidEncoding) {
            return ApiResponse.error(
                    400,
                    "INVALID_INPUT",
                    "예약 요청 정보를 확인해 주세요."
            );
        }

        return submit(body, cognitoSub);
    }

    // ========================================================
    // 3. 예약 요청 생성 및 검증
    // ========================================================
    private APIGatewayProxyResponseEvent submit(
            String json,
            String cognitoSub) {

        ReservationApiRequest apiRequest;

        // 프론트엔드 JSON을 API 요청 DTO로 변환한다.
        try {
            apiRequest = JsonUtils.fromJson(
                    json,
                    ReservationApiRequest.class
            );

        } catch (RuntimeException invalidJson) {
            return ApiResponse.error(
                    400,
                    "INVALID_INPUT",
                    "예약 요청 정보를 확인해 주세요."
            );
        }

        if (apiRequest == null) {
            return ApiResponse.error(
                    400,
                    "INVALID_INPUT",
                    "예약 요청 정보를 확인해 주세요."
            );
        }

        String requestId = apiRequest.requestId();

        // 내부 예약 데이터 생성 및 기본 유효성 검증
        ReservationRequest reservation;

        try {
            reservation = new ReservationRequest(
                    1,
                    requestId,
                    cognitoSub,
                    null,
                    apiRequest.passengers(),
                    apiRequest.legs()
            );

        } catch (IllegalArgumentException invalidRequest) {
            return ApiResponse.error(
                    400,
                    "INVALID_INPUT",
                    "예약 요청 정보를 확인해 주세요."
            );
        }

        // ====================================================
        // 4. 예약 요청 해시 생성
        // ====================================================
        String requestHash;

        try {
            requestHash = RequestHashUtils.generateHashHex(
                    reservation
            );

        } catch (RuntimeException hashFailure) {
            return ApiResponse.error(
                    500,
                    "INTERNAL_ERROR",
                    "예약 요청 처리 중 오류가 발생했습니다."
            );
        }

        // 해시가 포함된 최종 내부 예약 객체 생성
        reservation = new ReservationRequest(
                reservation.schemaVersion(),
                reservation.requestId(),
                reservation.cognitoSub(),
                requestHash,
                reservation.passengers(),
                reservation.legs()
        );
        // 동일 예약을 재접수해도 SQS와 DB에는 항상 같은 토큰 해시를 전송한다.
        String confirmationToken = generateConfirmationToken(reservation);
        String confirmationTokenHash = sha256Hex(confirmationToken);
        // ====================================================
        // 5. SQS 이벤트 생성
        // ====================================================
        ReservationEvent event = new ReservationEvent(
                EventType.RESERVATION_REQUESTED,
                requestId,
                cognitoSub,
                requestHash,
                confirmationTokenHash,
                reservation
        );

        // ====================================================
        // 6. SQS FIFO 전송
        // ====================================================
        if (queueUrl == null || queueUrl.isBlank()) {
            return queueFailure();
        }

        try {
            // 동일 예약의 후속 이벤트가 같은 MessageGroup에 들어가도록 구성한다.
            String messageGroupId = sha256Hex(
                    cognitoSub + '\0' + requestId
            );

            // 예약 이벤트와 결제 이벤트는 서로 다른 Deduplication ID를 사용한다.
            String deduplicationId = sha256Hex(
                    EventType.RESERVATION_REQUESTED.name()
                    + '\0' + cognitoSub
                    + '\0' + requestId
            );

            SendMessageRequest message = SendMessageRequest.builder()
                    .queueUrl(queueUrl)
                    .messageGroupId(messageGroupId)
                    .messageDeduplicationId(deduplicationId)
                    .messageBody(JsonUtils.toJson(event))
                    .build();

            SendMessageResponse response = sendMessage.apply(message);

            if (response == null
                    || response.messageId() == null
                    || response.messageId().isBlank()) {

                return queueFailure();
            }

            // SQS 접수 성공. 좌석 확보 또는 예약 확정을 의미하지 않는다.
            Map<String, Object> responseBody = new LinkedHashMap<>();

            responseBody.put("request_id", requestId);
            responseBody.put("status", "ACCEPTED");
            responseBody.put("confirmation_token", confirmationToken);

            return ApiResponse.success(202, responseBody);
        } catch (RuntimeException sendFailure) {
            return queueFailure();
        }
    }

    // ========================================================
    // 7. FIFO 식별자 해시 생성
    // ========================================================
    private static String sha256Hex(String value) {

        try {
            return HexFormat.of().formatHex(
                    MessageDigest.getInstance("SHA-256")
                            .digest(value.getBytes(UTF_8))
            );

        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    private String generateConfirmationToken(ReservationRequest request) {
        // ReservationRequest는 식별자에 NUL을 허용하지 않는다.
        String input = "reservation-v1\0" + request.cognitoSub() + '\0'
                + request.requestId() + '\0' + request.requestHash();
        try {
            Mac mac = Mac.getInstance("HmacSHA256");
            mac.init(tokenKey);
            return Base64.getUrlEncoder().withoutPadding()
                    .encodeToString(mac.doFinal(input.getBytes(UTF_8)));
        } catch (GeneralSecurityException failure) {
            throw new IllegalStateException("Cannot generate reservation token.", failure);
        }
    }

    // ========================================================
    // 8. SQS 전송 실패 응답
    // ========================================================
    private static APIGatewayProxyResponseEvent queueFailure() {

        return ApiResponse.error(
                503,
                "QUEUE_SEND_FAILED",
                "예약 요청 전송에 실패했습니다. 다시 시도해 주세요."
        );
    }
}
