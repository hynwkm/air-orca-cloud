/* 예약 요청에 필요한 사용자 식별자, 승객 정보, 항공편 정보, 좌석 배정 정보 및 요청 해시를 공통 데이터 구조로 관리 */
package com.airorca.common.dto;

import java.text.Normalizer;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * ============================================================ Air Orca -
 * Common Reservation Request DTO
 * ============================================================
 *
 * 역할: - Lambda 간 예약 요청 데이터 구조 통일 - Handle Payment에서 생성한 예약 요청 전달 - Create
 * Reservation의 SQS 메시지 생성에 사용 - Process Reservation의 예약 처리 데이터 제공 - 요청 해시 생성 및
 * 검증에 필요한 데이터 제공
 *
 * 구현 정책: - Java 21 record를 사용하여 불변 객체 구성 - Passenger, Leg, Assignment를 내부
 * record로 관리 - 최초 해시 생성 시 requestHash의 NULL 허용 - 승객 및 좌석 배정 정보의 기본 유효성 검증 -
 * List 방어적 복사를 통한 데이터 변경 방지
 *
 * 사용 대상: - handle_payment - create_reservation - process_reservation
 */
public record ReservationRequest(
        // 예약 요청 메시지 규격 버전
        int schemaVersion,
        // 예약 요청 고유 식별자
        String requestId,
        // Cognito에서 인증한 예약 소유자 식별자
        String cognitoSub,
        // 예약 요청 SHA-256 해시
        // 최초 객체 생성 시에는 NULL을 허용한다.
        String requestHash,
        // 예약에 포함된 승객 목록
        List<Passenger> passengers,
        // 항공편 구간 및 좌석 배정 목록
        List<Leg> legs
        ) {

    // ========================================================
    // 1. 예약 요청 기본 제한값
    // ========================================================
    // 현재 지원하는 예약 요청 메시지 버전
    private static final int SUPPORTED_SCHEMA_VERSION = 1;

    // 예약 가능한 최소 및 최대 승객 수
    private static final int MIN_PASSENGERS = 1;
    private static final int MAX_PASSENGERS = 5;

    // 편도 및 왕복 항공편 구간 수
    private static final int MIN_LEGS = 1;
    private static final int MAX_LEGS = 2;

    // DB 컬럼 및 예약 요청 문자열 길이 제한
    private static final int MAX_REQUEST_ID_LENGTH = 64;
    private static final int MAX_COGNITO_SUB_LENGTH = 128;
    private static final int MAX_NAME_LENGTH = 50;
    private static final int MAX_SEAT_NO_LENGTH = 4;

    // SHA-256 소문자 HEX 문자열 형식
    private static final String HASH_PATTERN = "[0-9a-f]{64}";

    /**
     * ReservationRequest Compact Constructor
     *
     * 예약 요청 객체 생성 시 기본 데이터 검증을 수행한다.
     *
     * requestHash는 최초 해시 생성 과정에서 아직 존재하지 않을 수 있으므로 NULL을 허용한다.
     */
    public ReservationRequest {

        // ====================================================
        // 1. 메시지 규격 버전 검증
        // ====================================================
        if (schemaVersion != SUPPORTED_SCHEMA_VERSION) {

            throw new IllegalArgumentException(
                    "Unsupported reservation schema version."
            );
        }

        // ====================================================
        // 2. 예약 요청 식별자 검증
        // ====================================================
        validateText(
                requestId,
                MAX_REQUEST_ID_LENGTH,
                "requestId"
        );

        // ====================================================
        // 3. Cognito 사용자 식별자 검증
        // ====================================================
        validateText(
                cognitoSub,
                MAX_COGNITO_SUB_LENGTH,
                "cognitoSub"
        );

        // ====================================================
        // 4. 요청 해시 형식 검증
        // ====================================================
        // 최초 해시 생성 시 NULL 허용
        // NULL이 아닌 경우 SHA-256 HEX 형식 검증
        if (requestHash != null
                && !requestHash.matches(HASH_PATTERN)) {

            throw new IllegalArgumentException(
                    "Request hash must be a lowercase "
                    + "64-character SHA-256 HEX string."
            );
        }

        // ====================================================
        // 5. 승객 및 항공편 구간 목록 검증
        // ====================================================
        passengers = copyRequiredList(
                passengers,
                MIN_PASSENGERS,
                MAX_PASSENGERS,
                "passengers"
        );

        legs = copyRequiredList(
                legs,
                MIN_LEGS,
                MAX_LEGS,
                "legs"
        );

        // ====================================================
        // 6. 승객 식별 번호 중복 검증
        // ====================================================
        Set<Integer> passengerRefs = new HashSet<>();

        for (Passenger passenger : passengers) {

            // 동일 예약에서 passengerRef는 중복될 수 없다.
            if (!passengerRefs.add(
                    passenger.passengerRef())) {

                throw new IllegalArgumentException(
                        "Duplicate passenger reference."
                );
            }
        }

        // ====================================================
        // 7. 항공편 및 좌석 배정 관계 검증
        // ====================================================
        Set<Long> flightIds = new HashSet<>();

        for (Leg leg : legs) {

            // 편도 및 왕복 예약에서 동일 flightId 중복 방지
            if (!flightIds.add(leg.flightId())) {

                throw new IllegalArgumentException(
                        "Duplicate flight ID."
                );
            }

            // 각 항공편 구간에는 모든 승객의 좌석이 필요하다.
            if (leg.assignments().size() != passengers.size()) {

                throw new IllegalArgumentException(
                        "Every passenger must have one seat "
                        + "assignment per flight."
                );
            }

            // 좌석 배정 대상 승객이 실제 승객 목록에 존재하는지 확인
            for (Assignment assignment : leg.assignments()) {

                if (!passengerRefs.contains(
                        assignment.passengerRef())) {

                    throw new IllegalArgumentException(
                            "Seat assignment references "
                            + "an unknown passenger."
                    );
                }
            }
        }
    }

    // ========================================================
    // 2. Passenger 내부 DTO
    // ========================================================
    /**
     * 예약에 포함된 실제 탑승객 정보
     *
     * Cognito 회원 이름과 실제 탑승객 이름은 구분한다.
     *
     * @param passengerRef 예약 내 승객 식별 번호
     * @param familyName 탑승객 성
     * @param givenName 탑승객 이름
     */
    public record Passenger(
            // 예약 요청 내 승객 식별 번호
            int passengerRef,
            // 탑승객 성
            String familyName,
            // 탑승객 이름
            String givenName
            ) {

        /**
         * Passenger Compact Constructor
         *
         * 승객 식별 번호 및 이름 유효성 검증
         */
        public Passenger {

            // 승객 식별 번호는 1 이상의 정수만 허용, DB의 SMALLINT UNSIGNED 범위 
            if (passengerRef < 1 || passengerRef > 65535) {

                throw new IllegalArgumentException(
                        "Passenger reference must be positive."
                );
            }

            // 승객 이름 정규화
            // 앞뒤 공백 제거 및 Unicode NFC 적용
            familyName = normalizeName(familyName);
            givenName = normalizeName(givenName);

            // 탑승객 성 유효성 검증
            validateText(
                    familyName,
                    MAX_NAME_LENGTH,
                    "familyName"
            );

            // 탑승객 이름 유효성 검증
            validateText(
                    givenName,
                    MAX_NAME_LENGTH,
                    "givenName"
            );
        }
    }

    // ========================================================
    // 3. Leg 내부 DTO
    // ========================================================
    /**
     * 예약에 포함된 항공편 구간 정보
     *
     * 편도 예약은 1개 구간, 왕복 예약은 2개 구간으로 구성한다.
     *
     * @param flightId 항공편 고유 식별자
     * @param assignments 해당 항공편의 승객별 좌석 배정 목록
     */
    public record Leg(
            // 항공편 고유 식별자
            long flightId,
            // 해당 항공편의 승객별 좌석 배정 목록
            List<Assignment> assignments
            ) {

        /**
         * Leg Compact Constructor
         *
         * 항공편 ID 및 좌석 배정 목록 검증
         */
        public Leg {

            // Java long의 양수 범위만 허용
            if (flightId < 1) {

                throw new IllegalArgumentException(
                        "Flight ID must be positive."
                );
            }

            // 좌석 배정 목록 검증 및 방어적 복사
            assignments = copyRequiredList(
                    assignments,
                    MIN_PASSENGERS,
                    MAX_PASSENGERS,
                    "assignments"
            );

            // 동일 항공편 내 중복 승객 배정 검증
            Set<Integer> assignedPassengerRefs
                    = new HashSet<>();

            // 동일 항공편 내 중복 좌석 배정 검증
            Set<String> assignedSeats
                    = new HashSet<>();

            for (Assignment assignment : assignments) {

                // 한 승객에게 동일 구간의 좌석을
                // 여러 개 배정하지 못하도록 검증
                if (!assignedPassengerRefs.add(
                        assignment.passengerRef())) {

                    throw new IllegalArgumentException(
                            "Passenger has multiple seat "
                            + "assignments for the same flight."
                    );
                }

                // 동일 항공편 내 하나의 좌석을
                // 여러 승객에게 배정하지 못하도록 검증
                if (!assignedSeats.add(
                        assignment.seatNo())) {

                    throw new IllegalArgumentException(
                            "Duplicate seat assignment "
                            + "for the same flight."
                    );
                }
            }
        }
    }

    // ========================================================
    // 4. Assignment 내부 DTO
    // ========================================================
    /**
     * 항공편 구간별 승객 좌석 배정 정보
     *
     * @param passengerRef 좌석을 배정받을 승객 식별 번호
     * @param seatNo 배정된 항공기 좌석 번호
     */
    public record Assignment(
            // 좌석을 배정받을 승객 식별 번호
            int passengerRef,
            // 항공기 좌석 번호
            String seatNo
            ) {

        /**
         * Assignment Compact Constructor
         *
         * 승객 식별 번호와 좌석 번호 검증
         */
        public Assignment {

            // 승객 식별 번호 검증
            if (passengerRef < 1) {

                throw new IllegalArgumentException(
                        "Passenger reference must be positive."
                );
            }

            // 좌석 번호 정규화
            // 앞뒤 공백 제거 및 영문 대문자 변환
            seatNo = normalizeSeatNo(seatNo);

            // 좌석 번호 유효성 검증
            validateText(
                    seatNo,
                    MAX_SEAT_NO_LENGTH,
                    "seatNo"
            );
        }
    }

    // ========================================================
    // 5. 공통 문자열 검증 메서드
    // ========================================================
    /**
     * 필수 문자열 유효성 검증
     *
     * NULL, 빈 문자열, 공백 문자열 및 최대 길이를 초과한 문자열을 거부한다.
     *
     * @param value 검증 대상 문자열
     * @param maxLength 최대 허용 문자 수
     * @param fieldName 검증 대상 필드명
     */
    private static void validateText(
            String value,
            int maxLength,
            String fieldName) {

        // 필수 문자열 누락 검증
        if (value == null || value.isBlank()) {

            throw new IllegalArgumentException(
                    fieldName + " must not be blank."
            );
        }

        // NUL 문자 포함 여부 검증
        if (value.indexOf('\0') >= 0) {

            throw new IllegalArgumentException(
                    fieldName + " must not contain NUL characters."
            );
        }

        // Unicode 문자 단위로 최대 길이 검증
        if (value.codePointCount(0, value.length())
                > maxLength) {

            throw new IllegalArgumentException(
                    fieldName + " exceeds maximum length."
            );
        }
    }

    // ========================================================
    // 6. 승객 이름 정규화
    // ========================================================
    /**
     * 승객 이름 정규화
     *
     * 앞뒤 공백을 제거하고 Unicode NFC 형식으로 통일한다. 이름 내부 공백 및 영문 대소문자는 유지한다.
     *
     * @param name 원본 탑승객 이름
     * @return 정규화된 탑승객 이름
     */
    private static String normalizeName(String name) {

        // NULL 검증은 validateText에서 수행한다.
        if (name == null) {
            return null;
        }

        return Normalizer.normalize(
                name.strip(),
                Normalizer.Form.NFC
        );
    }

    // ========================================================
    // 7. 좌석 번호 정규화
    // ========================================================
    /**
     * 좌석 번호 정규화
     *
     * 예: " 12a " -> "12A"
     *
     * Locale.ROOT를 사용하여 실행 환경의 언어 설정에 영향을 받지 않도록 구성한다.
     *
     * @param seatNo 원본 좌석 번호
     * @return 정규화된 좌석 번호
     */
    private static String normalizeSeatNo(String seatNo) {

        // NULL 검증은 validateText에서 수행한다.
        if (seatNo == null) {
            return null;
        }

        return seatNo.strip().toUpperCase(Locale.ROOT);
    }

    // ========================================================
    // 8. List 검증 및 방어적 복사
    // ========================================================
    /**
     * 필수 목록 검증 및 불변 목록 생성
     *
     * 목록 자체의 NULL 여부, 크기 및 내부 요소의 NULL 여부를 검증한다.
     *
     * 검증 후 List.copyOf()를 사용하여 외부에서 목록을 변경하지 못하도록 한다.
     *
     * @param values 원본 목록
     * @param minSize 최소 요소 수
     * @param maxSize 최대 요소 수
     * @param fieldName 검증 대상 필드명
     * @param <T> 목록 요소 자료형
     * @return 변경할 수 없는 목록
     */
    private static <T> List<T> copyRequiredList(
            List<T> values,
            int minSize,
            int maxSize,
            String fieldName) {

        // 목록 자체가 NULL인 경우 거부
        if (values == null) {

            throw new IllegalArgumentException(
                    fieldName + " must not be null."
            );
        }

        // 최소 및 최대 목록 크기 검증
        if (values.size() < minSize
                || values.size() > maxSize) {

            throw new IllegalArgumentException(
                    fieldName + " size is outside "
                    + "the allowed range."
            );
        }

        // 목록 내부 NULL 요소 검증
        for (T value : values) {

            if (value == null) {

                throw new IllegalArgumentException(
                        fieldName + " must not contain null values."
                );
            }
        }

        // 원본 목록과 분리된 불변 목록 반환
        return List.copyOf(values);
    }
}
