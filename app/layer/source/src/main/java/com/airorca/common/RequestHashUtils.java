/* 예약 요청 데이터를 정규화하고 SHA-256 해시를 생성하여 동일 요청의 중복 처리 및 예약 데이터 변경 여부를 확인하는 공통 클래스 */
package com.airorca.common;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.Comparator;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.regex.Pattern;

import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;

/**
 * ============================================================ Air Orca -
 * Common Request Hash Utility
 * ============================================================
 *
 * 역할: - 예약 요청 데이터 정규화 - SHA-256 요청 해시 생성 - 동일 예약 요청 여부 검증 - 예약 요청 데이터 변경 여부 확인
 * - DB 저장용 해시와 SQS 전달용 해시 간 변환
 *
 * 해시 계산 정책: - SHA-256 알고리즘 사용 - UTF-8 문자 인코딩 사용 - JSON 객체의 키를 사전순으로 정렬 - 승객 목록을
 * passenger_ref 오름차순으로 정렬 - 항공편 구간은 실제 여행 순서를 유지 - 좌석 배정 목록을 passenger_ref
 * 오름차순으로 정렬 - request_id 및 request_hash는 해시 계산에서 제외
 *
 * 사용 대상: - handle_payment - create_reservation - process_reservation
 */
public final class RequestHashUtils {

    // ========================================================
    // 1. 해시 알고리즘 및 출력 형식 설정
    // ========================================================
    // 요청 해시 생성 알고리즘
    private static final String HASH_ALGORITHM = "SHA-256";

    // SHA-256 해시를 소문자 HEX 문자열로 변환
    private static final HexFormat HEX_FORMAT = HexFormat.of();

    // SHA-256 해시의 유효한 HEX 문자열 형식
    private static final Pattern HASH_PATTERN
            = Pattern.compile("[0-9a-f]{64}");

    /**
     * 유틸리티 클래스의 인스턴스 생성 방지
     *
     * 모든 요청 해시 관련 기능은 static 메서드로 제공한다.
     */
    private RequestHashUtils() {
    }

    /**
     * 예약 요청의 SHA-256 해시 생성
     *
     * 정규화된 예약 요청 데이터를 JSON 문자열로 변환한 후 UTF-8 바이트 배열을 기반으로 SHA-256 해시를 계산한다.
     *
     * 최초 요청 해시 생성 시에는 ReservationRequest의 requestHash가 NULL이어도 된다.
     *
     * 반환된 32바이트 해시는 다음 DB 컬럼에 사용한다. - booking_request.request_hash -
     * operation_log.request_hash
     *
     * @param request 해시를 생성할 예약 요청 객체
     * @return SHA-256 해시 32바이트 배열
     */
    public static byte[] generateHash(
            ReservationRequest request) {

        // ====================================================
        // 1. 예약 요청 객체 검증
        // ====================================================
        if (request == null) {

            throw new IllegalArgumentException(
                    "Reservation request must not be null."
            );
        }

        // ====================================================
        // 2. 예약 요청 데이터 정규화
        // ====================================================
        Map<String, Object> canonicalRequest
                = buildCanonicalRequest(request);

        // ====================================================
        // 3. 정규화된 데이터를 JSON 문자열로 변환
        // ====================================================
        // 기존 JsonUtils를 사용하여 공통 JSON 형식 적용
        // 들여쓰기 및 불필요한 공백이 없는 JSON 문자열 생성
        String canonicalJson
                = JsonUtils.toJson(canonicalRequest);

        // ====================================================
        // 4. SHA-256 해시 생성
        // ====================================================
        try {

            // 호출마다 새로운 MessageDigest 객체를 생성한다.
            // MessageDigest는 여러 스레드에서 공유하지 않는다.
            MessageDigest digest
                    = MessageDigest.getInstance(HASH_ALGORITHM);

            // 정규화된 JSON을 UTF-8 바이트 배열로 변환
            byte[] requestBytes
                    = canonicalJson.getBytes(StandardCharsets.UTF_8);

            // SHA-256 해시 계산 및 32바이트 배열 반환
            return digest.digest(requestBytes);

        } catch (NoSuchAlgorithmException e) {

            // Java 21에서 SHA-256은 기본 지원되는 알고리즘이다.
            // 해당 알고리즘을 사용할 수 없는 경우 시스템 오류 처리
            throw new IllegalStateException(
                    "SHA-256 hash algorithm is unavailable.",
                    e
            );
        }
    }

    /**
     * 예약 요청의 SHA-256 HEX 문자열 생성
     *
     * SHA-256으로 생성한 32바이트 해시를 소문자 64자리 HEX 문자열로 변환한다.
     *
     * 사용 목적: - ReservationRequest.requestHash 설정 - Lambda 간 예약 요청 전달 - SQS 메시지
     * 생성
     *
     * @param request 해시를 생성할 예약 요청 객체
     * @return 소문자 64자리 SHA-256 HEX 문자열
     */
    public static String generateHashHex(
            ReservationRequest request) {

        // SHA-256 해시 생성
        byte[] hash = generateHash(request);

        // 32바이트 해시를 64자리 HEX 문자열로 변환
        return HEX_FORMAT.formatHex(hash);
    }

    /**
     * 예약 요청 해시 검증
     *
     * 예약 요청 데이터를 기반으로 SHA-256 해시를 다시 계산하고, 전달받은 expectedHash 및 요청에 포함된
     * requestHash와 비교한다.
     *
     * 최초 해시 생성 단계와 달리 검증 단계에서는 requestHash가 반드시 존재해야 한다.
     *
     * @param request 검증할 예약 요청 객체
     * @param expectedHash 비교 대상 SHA-256 HEX 문자열
     * @return 모든 해시가 일치하면 true, 그렇지 않으면 false
     */
    public static boolean verifyHash(
            ReservationRequest request,
            String expectedHash) {

        // ====================================================
        // 1. 예약 요청 및 해시 형식 검증
        // ====================================================
        if (request == null) {
            return false;
        }

        // 비교 대상 해시가 없거나 형식이 잘못된 경우
        if (!isValidHash(expectedHash)) {
            return false;
        }

        // 예약 요청에 포함된 해시가 없거나
        // 형식이 잘못된 경우 검증 실패
        if (!isValidHash(request.requestHash())) {
            return false;
        }

        // ====================================================
        // 2. 비교 대상 해시를 바이트 배열로 변환
        // ====================================================
        byte[] expectedHashBytes
                = hexToBytes(expectedHash);

        byte[] requestHashBytes
                = hexToBytes(request.requestHash());

        // ====================================================
        // 3. 실제 예약 요청 기반 해시 재계산
        // ====================================================
        byte[] actualHashBytes
                = generateHash(request);

        // ====================================================
        // 4. 요청 해시 일치 여부 검증
        // ====================================================
        // 실제 요청 데이터와 비교 대상 해시가 일치하는지 확인
        boolean expectedHashMatches
                = MessageDigest.isEqual(
                        actualHashBytes,
                        expectedHashBytes
                );

        // 실제 요청 데이터와 DTO 내부 해시가 일치하는지 확인
        boolean requestHashMatches
                = MessageDigest.isEqual(
                        actualHashBytes,
                        requestHashBytes
                );

        // 모든 해시가 일치하는 경우에만 검증 성공
        return expectedHashMatches && requestHashMatches;
    }

    /**
     * SHA-256 HEX 문자열을 바이트 배열로 변환
     *
     * SQS 또는 Lambda 간 전달에 사용한 64자리 HEX 문자열을 DB의 BINARY(32) 컬럼에 저장할 수 있도록 변환한다.
     *
     * @param hex 소문자 64자리 SHA-256 HEX 문자열
     * @return 32바이트 해시 배열
     * @throws IllegalArgumentException 해시 형식이 잘못된 경우
     */
    public static byte[] hexToBytes(String hex) {

        // SHA-256 HEX 문자열 형식 검증
        if (!isValidHash(hex)) {

            throw new IllegalArgumentException(
                    "Hash must be a lowercase "
                    + "64-character SHA-256 HEX string."
            );
        }

        // HEX 문자열을 원래의 바이트 배열로 변환
        return HEX_FORMAT.parseHex(hex);
    }

    // ========================================================
    // 2. 예약 요청 데이터 정규화
    // ========================================================
    /**
     * 해시 계산용 예약 요청 데이터 생성
     *
     * 실제 예약 내용을 판단하는 필드만 포함한다.
     *
     * 포함 필드: - schema_version - cognito_sub - passengers - legs
     *
     * 제외 필드: - request_id - request_hash - confirmation_token - PNR -
     * reservation_id - 요청 생성 시각
     *
     * @param request 원본 예약 요청 객체
     * @return 정규화된 예약 요청 Map
     */
    private static Map<String, Object> buildCanonicalRequest(
            ReservationRequest request) {

        // TreeMap을 사용하여 JSON 객체의 키를 사전순으로 정렬
        Map<String, Object> canonicalRequest
                = new TreeMap<>();

        // 메시지 규격 버전 포함
        canonicalRequest.put(
                "schema_version",
                request.schemaVersion()
        );

        // 예약 소유자의 Cognito 사용자 식별자 포함
        canonicalRequest.put(
                "cognito_sub",
                request.cognitoSub()
        );

        // 정규화된 승객 목록 포함
        canonicalRequest.put(
                "passengers",
                canonicalizePassengers(request.passengers())
        );

        // 정규화된 항공편 구간 목록 포함
        canonicalRequest.put(
                "legs",
                canonicalizeLegs(request.legs())
        );

        // request_id와 request_hash는 포함하지 않는다.
        return canonicalRequest;
    }

    // ========================================================
    // 3. 승객 목록 정규화
    // ========================================================
    /**
     * 승객 목록을 해시 계산용 데이터로 정규화
     *
     * passenger_ref 기준 오름차순으로 정렬하여 동일한 승객 목록의 입력 순서가 달라도 동일한 요청 해시가 생성되도록 구성한다.
     *
     * 승객 이름의 앞뒤 공백 제거 및 Unicode NFC 정규화는 ReservationRequest.Passenger 생성자에서
     * 수행한다.
     *
     * @param passengers 원본 승객 목록
     * @return 정규화된 승객 목록
     */
    private static List<Map<String, Object>>
            canonicalizePassengers(
                    List<Passenger> passengers) {

        return passengers.stream()
                // 승객 식별 번호 기준 오름차순 정렬
                // 원본 ReservationRequest의 목록은 변경하지 않는다.
                .sorted(
                        Comparator.comparingInt(
                                Passenger::passengerRef
                        )
                )
                // 각 승객을 정규화된 Map으로 변환
                .map(RequestHashUtils::canonicalizePassenger)
                // 정규화된 승객 목록 반환
                .toList();
    }

    /**
     * 개별 승객 데이터 정규화
     *
     * @param passenger 승객 정보
     * @return 정규화된 승객 Map
     */
    private static Map<String, Object> canonicalizePassenger(
            Passenger passenger) {

        // JSON 객체의 키를 사전순으로 정렬
        Map<String, Object> canonicalPassenger
                = new TreeMap<>();

        // 예약 내 승객 식별 번호
        canonicalPassenger.put(
                "passenger_ref",
                passenger.passengerRef()
        );

        // 정규화된 승객 성
        canonicalPassenger.put(
                "family_name",
                passenger.familyName()
        );

        // 정규화된 승객 이름
        canonicalPassenger.put(
                "given_name",
                passenger.givenName()
        );

        return canonicalPassenger;
    }

    // ========================================================
    // 4. 항공편 구간 목록 정규화
    // ========================================================
    /**
     * 항공편 구간 목록을 해시 계산용 데이터로 정규화
     *
     * 편도 및 왕복 항공편의 실제 여행 순서는 유지한다.
     *
     * 왕복 예약의 경우: - 첫 번째 구간: 출국편 - 두 번째 구간: 귀국편
     *
     * flight_id 기준으로 정렬하지 않는다.
     *
     * @param legs 원본 항공편 구간 목록
     * @return 정규화된 항공편 구간 목록
     */
    private static List<Map<String, Object>> canonicalizeLegs(
            List<Leg> legs) {

        return legs.stream()
                // 기존 항공편 구간 순서를 유지하면서 변환
                .map(RequestHashUtils::canonicalizeLeg)
                // 정규화된 항공편 구간 목록 반환
                .toList();
    }

    /**
     * 개별 항공편 구간 데이터 정규화
     *
     * @param leg 항공편 구간 정보
     * @return 정규화된 항공편 구간 Map
     */
    private static Map<String, Object> canonicalizeLeg(
            Leg leg) {

        // JSON 객체의 키를 사전순으로 정렬
        Map<String, Object> canonicalLeg
                = new TreeMap<>();

        // 항공편 고유 식별자
        canonicalLeg.put(
                "flight_id",
                leg.flightId()
        );

        // 해당 항공편의 정규화된 좌석 배정 목록
        canonicalLeg.put(
                "assignments",
                canonicalizeAssignments(leg.assignments())
        );

        return canonicalLeg;
    }

    // ========================================================
    // 5. 좌석 배정 목록 정규화
    // ========================================================
    /**
     * 좌석 배정 목록을 해시 계산용 데이터로 정규화
     *
     * passenger_ref 기준 오름차순으로 정렬한다.
     *
     * 좌석 번호의 앞뒤 공백 제거 및 대문자 변환은 ReservationRequest.Assignment 생성자에서 수행한다.
     *
     * @param assignments 원본 좌석 배정 목록
     * @return 정규화된 좌석 배정 목록
     */
    private static List<Map<String, Object>>
            canonicalizeAssignments(
                    List<Assignment> assignments) {

        return assignments.stream()
                // 승객 식별 번호 기준 오름차순 정렬
                .sorted(
                        Comparator.comparingInt(
                                Assignment::passengerRef
                        )
                )
                // 개별 좌석 배정 데이터를 Map으로 변환
                .map(RequestHashUtils::canonicalizeAssignment)
                // 정규화된 좌석 배정 목록 반환
                .toList();
    }

    /**
     * 개별 좌석 배정 데이터 정규화
     *
     * @param assignment 좌석 배정 정보
     * @return 정규화된 좌석 배정 Map
     */
    private static Map<String, Object> canonicalizeAssignment(
            Assignment assignment) {

        // JSON 객체의 키를 사전순으로 정렬
        Map<String, Object> canonicalAssignment
                = new TreeMap<>();

        // 좌석 배정 대상 승객 식별 번호
        canonicalAssignment.put(
                "passenger_ref",
                assignment.passengerRef()
        );

        // 정규화된 좌석 번호
        canonicalAssignment.put(
                "seat_no",
                assignment.seatNo()
        );

        return canonicalAssignment;
    }

    // ========================================================
    // 6. SHA-256 HEX 형식 검증
    // ========================================================
    /**
     * SHA-256 HEX 문자열 형식 확인
     *
     * NULL, 빈 문자열, 대문자 HEX 및 64자리 길이가 아닌 문자열은 허용하지 않는다.
     *
     * @param hash 검증할 해시 문자열
     * @return 유효한 SHA-256 HEX 문자열이면 true
     */
    private static boolean isValidHash(String hash) {

        return hash != null
                && HASH_PATTERN.matcher(hash).matches();
    }
}
