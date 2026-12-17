/* 더미 결제와 예약 결과 조회, 내 예약 목록 조회를 처리하는 Lambda */
package com.airorca;

import static java.nio.charset.StandardCharsets.UTF_8;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.sql.SQLException;
import java.util.Base64;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;

import com.airorca.BookingRepository.Booking;
import com.airorca.BookingRepository.HashMismatchException;
import com.airorca.common.ApiResponse;
import com.airorca.common.AuthUtils;
import com.airorca.common.JsonUtils;
import com.airorca.common.RequestHashUtils;
import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;
import com.airorca.common.exception.AuthenticationException;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

/**
 * ============================================================ Air Orca -
 * Handle Payment Handler
 * ============================================================
 *
 * 역할 - POST /payments에서 승인된 예약 요청을 저장하고 예약 접수 Lambda를 호출한다. - POST
 * /payments/result로 처리 상태를 확인하고 GET /reservations로 내 예약을 조회한다.
 *
 * 구현 정책 - 예약 접수에 성공하면 HTTP 202를 반환하고, 실제 좌석 확정은 예약 처리 Lambda에 맡긴다.
 */
public class HandlePaymentHandler implements RequestHandler<APIGatewayProxyRequestEvent, APIGatewayProxyResponseEvent> {

    // ========================================================
    // 1. 더미 결제 결과와 API 입력 형식
    // ========================================================
    private static final Set<String> OUTCOMES = Set.of("APPROVE", "DECLINE", "CANCEL");
    private static final SecureRandom RANDOM = new SecureRandom();

    // 인증 정보, 해시, 운임은 클라이언트로부터 받지 않는다.
    public record PaymentInput(String requestId, String outcome, List<Passenger> passengers, List<Leg> legs) {

    }

    public record ResultInput(String confirmationToken) {

    }

    // ========================================================
    // 2. DB 작업과 예약 접수 호출을 담당할 객체 준비
    // ========================================================
    private final BookingRepository bookings;
    private final ReservationInvoker invoker;

    public HandlePaymentHandler() {
        this(new BookingRepository(), new ReservationInvoker());
    }

    HandlePaymentHandler(BookingRepository bookings, ReservationInvoker invoker) {
        this.bookings = bookings;
        this.invoker = invoker;
    }

    // ========================================================
    // 3. Cognito 사용자 확인과 API 경로별 처리
    // ========================================================
    @Override
    public APIGatewayProxyResponseEvent handleRequest(APIGatewayProxyRequestEvent event, Context context) {
        try {
            // API Gateway의 Cognito Authorizer가 검증한 sub만 조회 및 등록에 사용한다.
            String sub = event == null ? null : AuthUtils.getCognitoSub(event);
            if (!fits(sub, 128) || sub.indexOf('\0') >= 0) {
                return unauthorized();
            }
            String resource = event.getResource() != null ? event.getResource() : event.getPath();
            String route = event.getHttpMethod() + " " + resource;
            if ("GET /reservations".equals(route)) {
                return ApiResponse.success(200, Map.of("reservations", bookings.list(sub)));
            }
            if (!"POST /payments".equals(route) && !"POST /payments/result".equals(route)) {
                return ApiResponse.error(404, "NOT_FOUND", "요청한 경로를 찾을 수 없습니다.");
            }
            if (event.getBody() == null || event.getBody().isBlank()
                    || Boolean.TRUE.equals(event.getIsBase64Encoded())) {
                return invalidInput();
            }
            return "POST /payments".equals(route) ? pay(event.getBody(), sub) : lookup(event.getBody(), sub);
        } catch (AuthenticationException missingClaims) {
            return unauthorized();
        } catch (HashMismatchException conflict) {
            return ApiResponse.error(409, "REQUEST_HASH_MISMATCH", "같은 요청 ID에 다른 예약 정보가 사용되었습니다.");
        } catch (SQLException | RuntimeException failure) {
            // SQL, 토큰 및 승객 정보는 응답과 로그에 포함하지 않는다.
            if (context != null && context.getLogger() != null) {
                context.getLogger().log("Payment request failed: " + failure.getClass().getSimpleName());
            }
            return ApiResponse.error(500, "INTERNAL_SERVER_ERROR", "요청을 처리하지 못했습니다.");
        }
    }

    // ========================================================
    // 4. 더미 결제 처리와 예약 접수
    // ========================================================
    private APIGatewayProxyResponseEvent pay(String json, String sub) throws SQLException, HashMismatchException {
        PaymentInput input;
        try {
            input = JsonUtils.fromJson(json, PaymentInput.class);
        } catch (RuntimeException malformedBody) {
            return invalidInput();
        }
        if (!valid(input)) {
            return invalidInput();
        }

        ReservationRequest request;
        try {
            request = signedRequest(input, sub);
        } catch (IllegalArgumentException invalidRequest) {
            return invalidInput();
        }

        // 거절·취소는 신규 저장하지 않는다. 이미 승인한 요청의 상태도 변경하지 않는다.
        if (!"APPROVE".equals(input.outcome())) {
            Booking existing = bookings.register(request, null);
            if (existing != null) {
                return result(existing);
            }
            String status = "DECLINE".equals(input.outcome()) ? "DECLINED" : "CANCELLED";
            return ApiResponse.success(200, Map.of("request_id", request.requestId(), "status", status));
        }

        // 조회용 난수 토큰의 원문은 접수 응답으로만 전달하고 DB에는 SHA-256 해시를 저장한다.
        // 신규 승인과 동일한 PENDING 재접수에만 토큰 해시를 저장한다.
        byte[] bytes = new byte[32];
        RANDOM.nextBytes(bytes);
        String token = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
        Booking booking = bookings.register(request, tokenHash(token));
        if (!"PENDING".equals(booking.status())) {
            return result(booking);
        }

        // DB 커밋 및 연결 반환 후 호출한다. 전송 여부가 불확실하면 같은 ID로 재시도한다.
        if (!invoker.submit(request)) {
            return ApiResponse.error(503, "SERVICE_UNAVAILABLE", "예약 접수를 확인할 수 없습니다. 같은 요청으로 다시 시도해 주세요.");
        }
        return ApiResponse.success(202,
                Map.of("request_id", booking.requestId(), "status", "PENDING", "confirmation_token", token));
    }

    // ========================================================
    // 5. 예약 결과 조회와 상태별 응답 생성
    // ========================================================
    private APIGatewayProxyResponseEvent lookup(String json, String sub) throws SQLException {
        ResultInput input;
        try {
            input = JsonUtils.fromJson(json, ResultInput.class);
        } catch (RuntimeException malformedBody) {
            return invalidInput();
        }
        if (input == null || input.confirmationToken() == null || input.confirmationToken().isBlank()) {
            return invalidInput();
        }
        // 타인 토큰과 존재하지 않는 토큰은 구분하지 않는다.
        Booking booking = bookings.find(sub, tokenHash(input.confirmationToken()));
        return booking == null ? ApiResponse.error(404, "NOT_FOUND", "예약 요청을 찾을 수 없습니다.") : result(booking);
    }

    private static byte[] tokenHash(String token) {
        try {
            return MessageDigest.getInstance("SHA-256").digest(token.getBytes(UTF_8));
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    // 재접수와 결과 조회가 동일한 최종 응답을 사용한다. PNR은 Worker에서 확정한다.
    private static APIGatewayProxyResponseEvent result(Booking booking) {
        String id = booking.requestId();
        String status = booking.status();
        return switch (status) {
            case "PENDING" ->
                ApiResponse.success(200, Map.of("request_id", id, "status", status));
            case "CONFIRMED" ->
                ApiResponse.success(200, Map.of("request_id", id, "status", status, "reservation_id",
                booking.reservationId(), "pnr", booking.pnr()));
            case "SEAT_CONFLICT" ->
                ApiResponse.success(200, Map.of("request_id", id, "status", status, "error",
                Map.of("code", "SEAT_CONFLICT", "message", "이미 예약되었거나 선택할 수 없는 좌석입니다.")));
            case "FAILED" ->
                ApiResponse.success(200, Map.of("request_id", id, "status", status, "error",
                Map.of("code", "RESERVATION_FAILED", "message", "예약 처리에 실패했습니다.")));
            default ->
                throw new IllegalStateException("Unknown booking status");
        };
    }

    private static APIGatewayProxyResponseEvent unauthorized() {
        return ApiResponse.error(401, "UNAUTHORIZED", "로그인이 필요합니다.");
    }

    // ========================================================
    // 6. 공통 예약 요청 생성과 입력값 검증
    // ========================================================
    static ReservationRequest signedRequest(PaymentInput input, String sub) {
        // 해시 계산에서 제외되는 requestHash는 계산 후 채운다.
        var unsigned = new ReservationRequest(1, input.requestId(), sub, null, input.passengers(), input.legs());
        return new ReservationRequest(1, input.requestId(), sub, RequestHashUtils.generateHashHex(unsigned),
                unsigned.passengers(), unsigned.legs());
    }

    // 한 요청에 승객 1~5명과 항공편 1~2개를 허용한다. 왕복이면 두 구간 모두 같은 승객을 배정한다.
    static boolean valid(PaymentInput input) {
        if (input == null || !fits(input.requestId(), 64) || input.requestId().indexOf('\0') >= 0
                || input.outcome() == null || !OUTCOMES.contains(input.outcome()) || input.passengers() == null
                || input.passengers().isEmpty() || input.passengers().size() > 5 || input.legs() == null
                || input.legs().isEmpty() || input.legs().size() > 2) {
            return false;
        }

        Set<Integer> refs = new HashSet<>();
        for (Passenger passenger : input.passengers()) {
            if (passenger == null || passenger.passengerRef() <= 0 || passenger.passengerRef() > 65535
                    || !refs.add(passenger.passengerRef()) || !fits(passenger.familyName(), 50)
                    || !fits(passenger.givenName(), 50)) {
                return false;
            }
        }

        // 구간마다 각 승객을 한 번씩 배정하고 동일 항공편의 좌석 중복을 막는다.
        Set<Long> flights = new HashSet<>();
        for (Leg leg : input.legs()) {
            if (leg == null || leg.flightId() <= 0 || !flights.add(leg.flightId()) || leg.assignments() == null
                    || leg.assignments().size() != refs.size()) {
                return false;
            }
            var remaining = new HashSet<>(refs);
            var seats = new TreeSet<>(String.CASE_INSENSITIVE_ORDER);
            for (var assignment : leg.assignments()) {
                if (assignment == null || !remaining.remove(assignment.passengerRef()) || !fits(assignment.seatNo(), 4)
                        || !seats.add(assignment.seatNo().strip())) {
                    return false;
                }
            }
        }
        return true;
    }

    private static boolean fits(String value, int limit) {
        return value != null && !value.isBlank() && value.codePointCount(0, value.length()) <= limit;
    }

    private static APIGatewayProxyResponseEvent invalidInput() {
        return ApiResponse.error(400, "INVALID_INPUT", "결제 요청 정보를 확인해 주세요.");
    }
}
