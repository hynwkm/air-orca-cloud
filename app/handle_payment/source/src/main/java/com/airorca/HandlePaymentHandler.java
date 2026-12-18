package com.airorca;

import static java.nio.charset.StandardCharsets.UTF_8;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Map;
import java.util.Set;

import com.airorca.BookingRepository.Booking;
import com.airorca.BookingRepository.HashMismatchException;
import com.airorca.BookingRepository.PaymentBooking;
import com.airorca.common.ApiResponse;
import com.airorca.common.AuthUtils;
import com.airorca.common.JsonUtils;
import com.airorca.common.exception.AuthenticationException;
import com.amazonaws.services.lambda.runtime.Context;
import com.amazonaws.services.lambda.runtime.RequestHandler;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyRequestEvent;
import com.amazonaws.services.lambda.runtime.events.APIGatewayProxyResponseEvent;

public class HandlePaymentHandler implements
        RequestHandler<APIGatewayProxyRequestEvent, APIGatewayProxyResponseEvent> {

    private static final Set<String> OUTCOMES
            = Set.of("APPROVE", "DECLINE", "CANCEL");

    public record PaymentInput(
            String requestId,
            String confirmationToken,
            String outcome
            ) {}

    public record ResultInput(String confirmationToken) {}

    private final BookingRepository bookings;
    private final ReservationInvoker invoker;

    public HandlePaymentHandler() {
        this(new BookingRepository(), new ReservationInvoker());
    }

    HandlePaymentHandler(BookingRepository bookings, ReservationInvoker invoker) {
        this.bookings = bookings;
        this.invoker = invoker;
    }

    @Override
    public APIGatewayProxyResponseEvent handleRequest(
            APIGatewayProxyRequestEvent event, Context context) {

        try {
            String sub = event == null ? null : AuthUtils.getCognitoSub(event);

            if (!fits(sub, 128) || sub.indexOf('\0') >= 0) {
                return unauthorized();
            }

            String resource = event.getResource() != null
                    ? event.getResource()
                    : event.getPath();

            if (context != null && context.getLogger() != null) {
                context.getLogger().log(
                        "Payment route: method=" + event.getHttpMethod()
                        + ", resource=" + event.getResource()
                        + ", path=" + event.getPath()
                );
            }

            String route = event.getHttpMethod() + " " + resource;

            if ("/api/reservations".equals(resource)) {
                route = event.getHttpMethod() + " /reservations";
            } else if ("/api/payments".equals(resource)) {
                route = event.getHttpMethod() + " /payments";
            } else if ("/api/payments/result".equals(resource)) {
                route = event.getHttpMethod() + " /payments/result";
            }

            if ("GET /reservations".equals(route)) {
                return ApiResponse.success(
                        200,
                        Map.of("reservations", bookings.list(sub))
                );
            }

            if (!"POST /payments".equals(route)
                    && !"POST /payments/result".equals(route)) {
                return ApiResponse.error(
                        404,
                        "NOT_FOUND",
                        "요청한 경로를 찾을 수 없습니다."
                );
            }

            if (event.getBody() == null
                    || event.getBody().isBlank()
                    || Boolean.TRUE.equals(event.getIsBase64Encoded())) {
                return invalidInput();
            }

            return "POST /payments".equals(route)
                    ? pay(event.getBody(), sub)
                    : lookup(event.getBody(), sub);

        } catch (AuthenticationException missingClaims) {
            return unauthorized();

        } catch (HashMismatchException conflict) {
            return ApiResponse.error(
                    409,
                    "REQUEST_HASH_MISMATCH",
                    "예약 요청 정보가 일치하지 않습니다."
            );

        } catch (Exception failure) {
            if (context != null && context.getLogger() != null) {
                context.getLogger().log(
                        "Payment request failed: "
                        + failure.getClass().getName()
                        + ": " + failure.getMessage()
                );
            }

            return ApiResponse.error(
                    500,
                    "INTERNAL_SERVER_ERROR",
                    "요청을 처리하지 못했습니다."
            );
        }
    }

    private APIGatewayProxyResponseEvent pay(String json, String sub)
            throws Exception {

        PaymentInput input;

        try {
            input = JsonUtils.fromJson(json, PaymentInput.class);
        } catch (RuntimeException malformedBody) {
            return invalidInput();
        }

        if (!valid(input)) {
            return invalidInput();
        }

        PaymentBooking payment = bookings.findForPayment(
                sub,
                input.requestId(),
                tokenHash(input.confirmationToken())
        );

        if (payment == null) {
            return ApiResponse.error(
                    404,
                    "NOT_FOUND",
                    "예약 요청을 찾을 수 없습니다."
            );
        }

        Booking booking = payment.booking();

        if (!"PAYMENT_PENDING".equals(booking.status())) {
            return result(booking);
        }

        if ("DECLINE".equals(input.outcome())) {
            return ApiResponse.success(
                    200,
                    Map.of(
                            "request_id", booking.requestId(),
                            "status", "DECLINED"
                    )
            );
        }

        if ("CANCEL".equals(input.outcome())) {
            return ApiResponse.success(
                    200,
                    Map.of(
                            "request_id", booking.requestId(),
                            "status", "CANCELLED"
                    )
            );
        }

        if (!invoker.submit(payment.event())) {
            return ApiResponse.error(
                    503,
                    "SERVICE_UNAVAILABLE",
                    "결제 결과 전송을 확인할 수 없습니다. 다시 시도해 주세요."
            );
        }

        return ApiResponse.success(
                202,
                Map.of(
                        "request_id", booking.requestId(),
                        "status", "PAYMENT_PENDING"
                )
        );
    }

    private APIGatewayProxyResponseEvent lookup(String json, String sub)
            throws Exception {

        ResultInput input;

        try {
            input = JsonUtils.fromJson(json, ResultInput.class);
        } catch (RuntimeException malformedBody) {
            return invalidInput();
        }

        if (input == null
                || input.confirmationToken() == null
                || input.confirmationToken().isBlank()) {
            return invalidInput();
        }

        Booking booking = bookings.find(
                sub,
                tokenHash(input.confirmationToken())
        );

        return booking == null
                ? ApiResponse.error(
                        404,
                        "NOT_FOUND",
                        "예약 요청을 찾을 수 없습니다."
                )
                : result(booking);
    }

    private static byte[] tokenHash(String token) {
        try {
            return MessageDigest.getInstance("SHA-256")
                    .digest(token.getBytes(UTF_8));
        } catch (NoSuchAlgorithmException impossible) {
            throw new IllegalStateException(impossible);
        }
    }

    private static APIGatewayProxyResponseEvent result(Booking booking) {
        String id = booking.requestId();
        String status = booking.status();

        return switch (status) {
            case "PENDING", "SEATS_HELD", "PAYMENT_PENDING" ->
                ApiResponse.success(
                200,
                Map.of("request_id", id, "status", status)
                );

            case "CONFIRMED" ->
                ApiResponse.success(
                200,
                Map.of(
                "request_id", id,
                "status", status,
                "reservation_id", booking.reservationId(),
                "pnr", booking.pnr()
                )
                );

            case "SEAT_CONFLICT" ->
                ApiResponse.success(
                200,
                Map.of(
                "request_id", id,
                "status", status,
                "error", Map.of(
                "code", "SEAT_CONFLICT",
                "message", "이미 예약되었거나 선택할 수 없는 좌석입니다."
                )
                )
                );

            case "EXPIRED" ->
                ApiResponse.success(
                200,
                Map.of(
                "request_id", id,
                "status", status
                )
                );

            case "FAILED" ->
                ApiResponse.success(
                200,
                Map.of(
                "request_id", id,
                "status", status,
                "error", Map.of(
                "code", "RESERVATION_FAILED",
                "message", "예약 처리에 실패했습니다."
                )
                )
                );

            default ->
                throw new IllegalStateException("Unknown booking status");
        };
    }

    static boolean valid(PaymentInput input) {
        return input != null
                && fits(input.requestId(), 64)
                && input.requestId().indexOf('\0') < 0
                && input.confirmationToken() != null
                && input.confirmationToken().matches("[A-Za-z0-9_-]{43}")
                && input.outcome() != null
                && OUTCOMES.contains(input.outcome());
    }

    private static boolean fits(String value, int limit) {
        return value != null
                && !value.isBlank()
                && value.codePointCount(0, value.length()) <= limit;
    }

    private static APIGatewayProxyResponseEvent unauthorized() {
        return ApiResponse.error(
                401,
                "UNAUTHORIZED",
                "로그인이 필요합니다."
        );
    }

    private static APIGatewayProxyResponseEvent invalidInput() {
        return ApiResponse.error(
                400,
                "INVALID_INPUT",
                "결제 요청 정보를 확인해 주세요."
        );
    }
}
