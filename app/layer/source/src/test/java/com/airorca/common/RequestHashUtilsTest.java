/* SHA-256 해시 생성, HEX 변환, 정규화 규칙, 예약 요청 데이터 변경 감지 및 해시 검증 기능을 테스트 */
 /* 추가로 ReservationRequest의 데이터 검증과 불변성도 확인 */
package com.airorca.common;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.HexFormat;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertArrayEquals;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;

import com.airorca.common.dto.ReservationRequest;
import com.airorca.common.dto.ReservationRequest.Assignment;
import com.airorca.common.dto.ReservationRequest.Leg;
import com.airorca.common.dto.ReservationRequest.Passenger;

/**
 * ============================================================ Air Orca -
 * Common Request Hash Utility Unit Test
 * ============================================================
 *
 * 테스트 목적: - SHA-256 요청 해시 생성 검증 - 32바이트 해시 및 64자리 HEX 문자열 검증 - 최초 요청의 NULL 해시
 * 허용 검증 - 승객 및 좌석 배정 목록 정규화 검증 - 승객 이름 및 좌석 번호 정규화 검증 - 예약 데이터 변경에 따른 해시 변경 검증
 * - 요청 해시 및 비교 대상 해시 일치 여부 검증 - ReservationRequest DTO 유효성 및 불변성 검증
 *
 * 실제 SQS, Lambda 또는 데이터베이스에 연결하지 않는다.
 */
class RequestHashUtilsTest {

    // ========================================================
    // 1. 테스트용 공통 설정
    // ========================================================
    private static final String TEST_REQUEST_ID
            = "test-request-001";

    private static final String TEST_COGNITO_SUB
            = "test-sub";

    // 유효한 형식이지만 실제 요청과 일치하지 않는 해시
    private static final String INCORRECT_HASH
            = "0".repeat(64);

    // ========================================================
    // 2. SHA-256 해시 기본 생성 테스트
    // ========================================================
    /**
     * 최초 요청의 requestHash가 NULL인 상태에서도 SHA-256 해시를 생성할 수 있는지 검증한다.
     */
    @Test
    @DisplayName("최초 NULL 요청 해시 상태에서 SHA-256 생성")
    void shouldGenerateHashForInitialRequest() {

        ReservationRequest request = createInitialRequest();

        // 최초 요청 객체의 해시가 NULL인지 확인
        assertNull(request.requestHash());

        // SHA-256 해시 생성
        byte[] hash = RequestHashUtils.generateHash(request);

        assertNotNull(hash);

        // SHA-256은 256bit, 즉 32바이트이다.
        assertEquals(32, hash.length);
    }

    /**
     * SHA-256 해시가 소문자 64자리 HEX 문자열로 정상적으로 변환되는지 검증한다.
     */
    @Test
    @DisplayName("SHA-256 소문자 64자리 HEX 생성")
    void shouldGenerateHashHex() {

        ReservationRequest request = createInitialRequest();

        String hash = RequestHashUtils.generateHashHex(request);

        assertNotNull(hash);
        assertEquals(64, hash.length());

        // 소문자 HEX 형식 확인
        assertTrue(hash.matches("[0-9a-f]{64}"));
    }

    /**
     * 동일한 예약 요청에 대해 항상 같은 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("동일 예약 요청의 해시 일관성 검증")
    void shouldGenerateSameHashForSameRequest() {

        ReservationRequest request = createInitialRequest();

        String firstHash
                = RequestHashUtils.generateHashHex(request);

        String secondHash
                = RequestHashUtils.generateHashHex(request);

        assertEquals(firstHash, secondHash);
    }

    /**
     * 사전에 계산한 SHA-256 기준값과 비교하여 해시 알고리즘 및 정규화 규칙을 검증한다.
     *
     * 단순히 동일 메서드의 결과를 반복 비교하는 것뿐 아니라 JSON 키 정렬, UTF-8 변환 및 해시 계산의 일관성을 고정된
     * 기대값으로 검증한다.
     */
    @Test
    @DisplayName("정규화된 예약 요청의 SHA-256 기준값 검증")
    void shouldMatchKnownHashValue() {

        ReservationRequest request = createInitialRequest();

        // 현재 schema_version 1 정규화 규칙의 고정 기준값
        String expectedHash
                = "f13fcf400d6b4ee49c6286d97175627c"
                + "94891d1b503aa862726081826f3ae95b";

        assertEquals(
                expectedHash,
                RequestHashUtils.generateHashHex(request)
        );
    }

    // ========================================================
    // 3. HEX 및 바이트 배열 변환 테스트
    // ========================================================
    /**
     * HEX 문자열을 DB 저장용 32바이트 배열로 정상적으로 변환하는지 검증한다.
     */
    @Test
    @DisplayName("HEX 문자열의 BINARY(32) 변환")
    void shouldConvertHexToBytes() {

        ReservationRequest request = createInitialRequest();

        byte[] originalHash
                = RequestHashUtils.generateHash(request);

        String hexHash
                = RequestHashUtils.generateHashHex(request);

        byte[] convertedHash
                = RequestHashUtils.hexToBytes(hexHash);

        assertEquals(32, convertedHash.length);

        // 원본 해시와 변환 결과 일치 확인
        assertArrayEquals(originalHash, convertedHash);
    }

    /**
     * 바이트 배열과 HEX 문자열 간 왕복 변환 시 원본 데이터가 유지되는지 검증한다.
     */
    @Test
    @DisplayName("HEX 및 바이트 배열 왕복 변환")
    void shouldPreserveHashDuringHexConversion() {

        String originalHex
                = RequestHashUtils.generateHashHex(
                        createInitialRequest()
                );

        byte[] bytes
                = RequestHashUtils.hexToBytes(originalHex);

        String restoredHex
                = HexFormat.of().formatHex(bytes);

        assertEquals(originalHex, restoredHex);
    }

    // ========================================================
    // 4. 정상 요청 해시 검증 테스트
    // ========================================================
    /**
     * DTO 내부 해시와 실제 계산 결과 및 비교 대상 해시가 모두 일치하는 경우 검증에 성공하는지 확인한다.
     */
    @Test
    @DisplayName("정상 예약 요청 해시 검증 성공")
    void shouldVerifyValidRequestHash() {

        ReservationRequest request
                = createSignedRequest(createInitialRequest());

        assertTrue(
                RequestHashUtils.verifyHash(
                        request,
                        request.requestHash()
                )
        );
    }

    /**
     * 실제 계산 결과와 비교 대상 해시가 일치하지 않으면 검증에 실패하는지 확인한다.
     */
    @Test
    @DisplayName("잘못된 비교 대상 해시 검증 실패")
    void shouldRejectIncorrectExpectedHash() {

        ReservationRequest request
                = createSignedRequest(createInitialRequest());

        assertFalse(
                RequestHashUtils.verifyHash(
                        request,
                        INCORRECT_HASH
                )
        );
    }

    /**
     * 실제 데이터와 비교 대상 해시가 일치하더라도 DTO 내부의 해시가 잘못된 경우 검증에 실패해야 한다.
     */
    @Test
    @DisplayName("DTO 내부 요청 해시 불일치 거부")
    void shouldRejectIncorrectEmbeddedHash() {

        ReservationRequest initialRequest
                = createInitialRequest();

        String correctHash
                = RequestHashUtils.generateHashHex(initialRequest);

        // 실제 요청과 다른 해시를 DTO 내부에 설정
        ReservationRequest modifiedRequest
                = new ReservationRequest(
                        initialRequest.schemaVersion(),
                        initialRequest.requestId(),
                        initialRequest.cognitoSub(),
                        INCORRECT_HASH,
                        initialRequest.passengers(),
                        initialRequest.legs()
                );

        assertFalse(
                RequestHashUtils.verifyHash(
                        modifiedRequest,
                        correctHash
                )
        );
    }

    /**
     * 최초 해시 생성은 NULL 상태를 허용하지만 최종 검증에서는 NULL 해시를 거부해야 한다.
     */
    @Test
    @DisplayName("NULL 내부 요청 해시 검증 실패")
    void shouldRejectMissingRequestHash() {

        ReservationRequest request
                = createInitialRequest();

        String hash
                = RequestHashUtils.generateHashHex(request);

        assertFalse(
                RequestHashUtils.verifyHash(request, hash)
        );
    }

    // ========================================================
    // 5. 해시 계산 제외 필드 테스트
    // ========================================================
    /**
     * request_id는 해시 계산 대상이 아니므로 값이 변경되어도 동일한 해시가 생성되어야 한다.
     */
    @Test
    @DisplayName("request_id 변경 시 동일 해시 유지")
    void shouldExcludeRequestIdFromHash() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest modified
                = new ReservationRequest(
                        original.schemaVersion(),
                        "different-request-id",
                        original.cognitoSub(),
                        null,
                        original.passengers(),
                        original.legs()
                );

        assertEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(modified)
        );
    }

    /**
     * request_hash 자체는 해시 계산 대상에서 제외한다.
     */
    @Test
    @DisplayName("request_hash 필드를 해시 계산에서 제외")
    void shouldExcludeRequestHashFromHash() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest signed
                = createSignedRequest(original);

        assertEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(signed)
        );
    }

    // ========================================================
    // 6. 승객 및 좌석 배정 목록 정렬 테스트
    // ========================================================
    /**
     * 승객 목록의 입력 순서만 변경된 경우 동일한 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("승객 목록 순서 변경 시 동일 해시 유지")
    void shouldNormalizePassengerOrder() {

        Passenger first = new Passenger(
                1, "Kim", "Haneul"
        );

        Passenger second = new Passenger(
                2, "Lee", "Bada"
        );

        List<Leg> legs = List.of(
                new Leg(
                        1001L,
                        List.of(
                                new Assignment(1, "12A"),
                                new Assignment(2, "12B")
                        )
                )
        );

        ReservationRequest original
                = new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        List.of(first, second),
                        legs
                );

        // 동일한 승객 정보를 역순으로 전달
        ReservationRequest reordered
                = new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        List.of(second, first),
                        legs
                );

        assertEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(reordered)
        );
    }

    /**
     * 좌석 배정 목록의 입력 순서만 변경된 경우 동일한 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("좌석 배정 목록 순서 변경 시 동일 해시 유지")
    void shouldNormalizeAssignmentOrder() {

        List<Passenger> passengers = List.of(
                new Passenger(1, "Kim", "Haneul"),
                new Passenger(2, "Lee", "Bada")
        );

        Assignment first = new Assignment(1, "12A");

        Assignment second = new Assignment(2, "12B");

        ReservationRequest original
                = new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        passengers,
                        List.of(
                                new Leg(
                                        1001L,
                                        List.of(first, second)
                                )
                        )
                );

        // 동일한 좌석 배정 정보를 역순으로 전달
        ReservationRequest reordered
                = new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        passengers,
                        List.of(
                                new Leg(
                                        1001L,
                                        List.of(second, first)
                                )
                        )
                );

        assertEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(reordered)
        );
    }

    // ========================================================
    // 7. 문자열 정규화 테스트
    // ========================================================
    /**
     * 좌석 번호의 대소문자 및 앞뒤 공백만 다른 경우 동일한 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("좌석 번호 대문자 및 공백 정규화")
    void shouldNormalizeSeatNumber() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest modified
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        "Kim",
                        "Haneul",
                        1001L,
                        " 12a "
                );

        // 좌석 번호가 정규화되었는지 확인
        assertEquals(
                "12A",
                modified.legs().getFirst()
                        .assignments().getFirst().seatNo()
        );

        assertEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(modified)
        );
    }

    /**
     * 승객 이름의 앞뒤 공백만 변경된 경우 동일한 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("승객 이름 앞뒤 공백 정규화")
    void shouldNormalizePassengerNameWhitespace() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest modified
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        " Kim ",
                        " Haneul ",
                        1001L,
                        "12A"
                );

        assertEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(modified)
        );
    }

    /**
     * 동일한 Unicode 문자가 서로 다른 조합 형태로 표현되어도 NFC 정규화 이후 동일한 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("승객 이름 Unicode NFC 정규화")
    void shouldNormalizeUnicodePassengerName() {

        // 완성형 Unicode 문자
        ReservationRequest composed
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        "Kim",
                        "Jos\u00E9",
                        1001L,
                        "12A"
                );

        // 기본 문자와 결합 문자의 조합
        ReservationRequest decomposed
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        "Kim",
                        "Jose\u0301",
                        1001L,
                        "12A"
                );

        assertEquals(
                RequestHashUtils.generateHashHex(composed),
                RequestHashUtils.generateHashHex(decomposed)
        );
    }

    // ========================================================
    // 8. 실제 예약 데이터 변경 감지 테스트
    // ========================================================
    /**
     * 승객 이름이 실제로 변경되면 다른 해시가 생성되어야 한다.
     */
    @Test
    @DisplayName("승객 이름 변경 감지")
    void shouldDetectPassengerNameChange() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest modified
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        "Kim",
                        "Bada",
                        1001L,
                        "12A"
                );

        assertNotEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(modified)
        );
    }

    /**
     * 승객 이름 내부 공백 및 영문 대소문자는 정규화 과정에서 변경하지 않는다.
     */
    @Test
    @DisplayName("승객 이름 내부 공백 및 대소문자 변경 감지")
    void shouldPreserveNameCaseAndInternalWhitespace() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest changedCase
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        "Kim",
                        "HANEUL",
                        1001L,
                        "12A"
                );

        ReservationRequest changedWhitespace
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        "Kim",
                        "Ha Neul",
                        1001L,
                        "12A"
                );

        assertNotEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(changedCase)
        );

        assertNotEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(changedWhitespace)
        );
    }

    /**
     * 실제 배정 좌석이 변경된 경우 다른 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("배정 좌석 변경 감지")
    void shouldDetectSeatChange() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest modified
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        "Kim",
                        "Haneul",
                        1001L,
                        "12B"
                );

        assertNotEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(modified)
        );
    }

    /**
     * 예약 대상 항공편이 변경된 경우 다른 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("항공편 ID 변경 감지")
    void shouldDetectFlightChange() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest modified
                = createSinglePassengerRequest(
                        TEST_COGNITO_SUB,
                        "Kim",
                        "Haneul",
                        1002L,
                        "12A"
                );

        assertNotEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(modified)
        );
    }

    /**
     * 예약 소유자가 변경된 경우 다른 해시가 생성되는지 검증한다.
     */
    @Test
    @DisplayName("Cognito 사용자 식별자 변경 감지")
    void shouldDetectCognitoSubChange() {

        ReservationRequest original
                = createInitialRequest();

        ReservationRequest modified
                = createSinglePassengerRequest(
                        "different-user-sub",
                        "Kim",
                        "Haneul",
                        1001L,
                        "12A"
                );

        assertNotEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(modified)
        );
    }

    /**
     * 왕복 예약의 출국편 및 귀국편 순서가 변경되면 다른 해시가 생성되어야 한다.
     */
    @Test
    @DisplayName("항공편 여행 구간 순서 변경 감지")
    void shouldPreserveLegOrder() {

        List<Passenger> passengers = List.of(
                new Passenger(1, "Kim", "Haneul")
        );

        Leg outbound = new Leg(
                1001L,
                List.of(new Assignment(1, "12A"))
        );

        Leg inbound = new Leg(
                1002L,
                List.of(new Assignment(1, "14A"))
        );

        ReservationRequest original
                = new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        passengers,
                        List.of(outbound, inbound)
                );

        // 여행 구간 순서를 변경
        ReservationRequest reordered
                = new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        passengers,
                        List.of(inbound, outbound)
                );

        assertNotEquals(
                RequestHashUtils.generateHashHex(original),
                RequestHashUtils.generateHashHex(reordered)
        );
    }

    /**
     * 실제 예약 데이터가 변경되었지만 기존 해시를 그대로 사용하는 경우 검증에 실패해야 한다.
     */
    @Test
    @DisplayName("예약 데이터 변경 후 기존 해시 재사용 거부")
    void shouldRejectModifiedRequestWithOldHash() {

        ReservationRequest original
                = createSignedRequest(createInitialRequest());

        ReservationRequest modified
                = new ReservationRequest(
                        original.schemaVersion(),
                        original.requestId(),
                        original.cognitoSub(),
                        original.requestHash(),
                        original.passengers(),
                        List.of(
                                new Leg(
                                        1001L,
                                        List.of(
                                                new Assignment(1, "12B")
                                        )
                                )
                        )
                );

        assertFalse(
                RequestHashUtils.verifyHash(
                        modified,
                        original.requestHash()
                )
        );
    }

    // ========================================================
    // 9. 잘못된 해시 입력 테스트
    // ========================================================
    /**
     * NULL 예약 객체의 해시 생성을 거부하는지 검증한다.
     */
    @Test
    @DisplayName("NULL 예약 요청의 해시 생성 거부")
    void shouldRejectNullRequestForHashGeneration() {

        assertThrows(
                IllegalArgumentException.class,
                () -> RequestHashUtils.generateHash(null)
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> RequestHashUtils.generateHashHex(null)
        );
    }

    /**
     * 잘못된 예약 객체 또는 비교 대상 해시에 대해 검증 실패를 반환하는지 확인한다.
     */
    @Test
    @DisplayName("잘못된 요청 및 비교 대상 해시 거부")
    void shouldRejectInvalidHashVerificationInput() {

        ReservationRequest request
                = createSignedRequest(createInitialRequest());

        assertFalse(
                RequestHashUtils.verifyHash(
                        null,
                        request.requestHash()
                )
        );

        assertFalse(
                RequestHashUtils.verifyHash(request, null)
        );

        assertFalse(
                RequestHashUtils.verifyHash(request, "")
        );

        assertFalse(
                RequestHashUtils.verifyHash(request, "invalid-hash")
        );

        assertFalse(
                RequestHashUtils.verifyHash(
                        request,
                        "A".repeat(64)
                )
        );
    }

    /**
     * 잘못된 HEX 문자열을 바이트 배열로 변환할 때 예외가 발생하는지 검증한다.
     */
    @Test
    @DisplayName("잘못된 SHA-256 HEX 문자열 변환 거부")
    void shouldRejectInvalidHexStrings() {

        // NULL 입력 거부
        assertThrows(
                IllegalArgumentException.class,
                () -> RequestHashUtils.hexToBytes(null)
        );

        // 빈 문자열 입력 거부
        assertThrows(
                IllegalArgumentException.class,
                () -> RequestHashUtils.hexToBytes("")
        );

        // SHA-256 HEX 길이 불일치 거부
        assertThrows(
                IllegalArgumentException.class,
                () -> RequestHashUtils.hexToBytes("abc123")
        );

        // HEX 범위에 없는 문자 입력 거부
        assertThrows(
                IllegalArgumentException.class,
                () -> RequestHashUtils.hexToBytes(
                        "g".repeat(64)
                )
        );

        // 대문자 HEX 입력 거부
        assertThrows(
                IllegalArgumentException.class,
                () -> RequestHashUtils.hexToBytes(
                        "A".repeat(64)
                )
        );
    }

    // ========================================================
    // 10. ReservationRequest DTO 유효성 검증
    // ========================================================
    /**
     * 현재 지원하지 않는 메시지 규격 버전을 거부한다.
     */
    @Test
    @DisplayName("지원하지 않는 예약 메시지 버전 거부")
    void shouldRejectUnsupportedSchemaVersion() {

        ReservationRequest request
                = createInitialRequest();

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        2,
                        request.requestId(),
                        request.cognitoSub(),
                        null,
                        request.passengers(),
                        request.legs()
                )
        );
    }

    /**
     * 예약 요청 식별자 및 Cognito 사용자 식별자의 누락을 거부하는지 검증한다.
     */
    @Test
    @DisplayName("예약 요청 및 사용자 식별자 누락 거부")
    void shouldRejectMissingRequestIdentifiers() {

        ReservationRequest request
                = createInitialRequest();

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        null,
                        request.cognitoSub(),
                        null,
                        request.passengers(),
                        request.legs()
                )
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        request.requestId(),
                        "   ",
                        null,
                        request.passengers(),
                        request.legs()
                )
        );
    }

    /**
     * ReservationRequest 생성 시 NULL이 아닌 해시는 반드시 SHA-256 소문자 HEX 형식이어야 한다.
     */
    @Test
    @DisplayName("DTO 생성 시 잘못된 해시 형식 거부")
    void shouldRejectInvalidRequestHashFormat() {

        ReservationRequest request
                = createInitialRequest();

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        request.requestId(),
                        request.cognitoSub(),
                        "invalid-hash",
                        request.passengers(),
                        request.legs()
                )
        );
    }

    /**
     * 동일 예약 내 중복된 승객 식별 번호를 거부한다.
     */
    @Test
    @DisplayName("중복 승객 식별 번호 거부")
    void shouldRejectDuplicatePassengers() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        List.of(
                                new Passenger(1, "Kim", "Haneul"),
                                new Passenger(1, "Lee", "Bada")
                        ),
                        List.of(
                                new Leg(
                                        1001L,
                                        List.of(
                                                new Assignment(1, "12A"),
                                                new Assignment(2, "12B")
                                        )
                                )
                        )
                )
        );
    }

    /**
     * 동일 항공편에 같은 좌석을 여러 승객에게 배정하는 요청을 거부한다.
     */
    @Test
    @DisplayName("동일 항공편 내 중복 좌석 배정 거부")
    void shouldRejectDuplicateSeatAssignments() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new Leg(
                        1001L,
                        List.of(
                                new Assignment(1, "12A"),
                                new Assignment(2, "12A")
                        )
                )
        );
    }

    /**
     * 정규화 이후 동일한 좌석이 되는 경우에도 중복 배정으로 처리하는지 검증한다.
     */
    @Test
    @DisplayName("정규화 이후 중복 좌석 배정 거부")
    void shouldRejectNormalizedDuplicateSeats() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new Leg(
                        1001L,
                        List.of(
                                new Assignment(1, "12A"),
                                new Assignment(2, " 12a ")
                        )
                )
        );
    }

    /**
     * 동일 항공편에서 한 승객에게 여러 좌석을 배정하는 요청을 거부한다.
     */
    @Test
    @DisplayName("동일 승객의 복수 좌석 배정 거부")
    void shouldRejectMultipleSeatsForSamePassenger() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new Leg(
                        1001L,
                        List.of(
                                new Assignment(1, "12A"),
                                new Assignment(1, "12B")
                        )
                )
        );
    }

    /**
     * 승객 목록에 존재하지 않는 passenger_ref를 사용하는 좌석 배정 요청을 거부한다.
     */
    @Test
    @DisplayName("존재하지 않는 승객의 좌석 배정 거부")
    void shouldRejectUnknownPassengerAssignment() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        List.of(
                                new Passenger(1, "Kim", "Haneul")
                        ),
                        List.of(
                                new Leg(
                                        1001L,
                                        List.of(
                                                new Assignment(2, "12A")
                                        )
                                )
                        )
                )
        );
    }

    /**
     * 일부 승객에게 좌석이 배정되지 않은 예약 요청을 거부하는지 검증한다.
     */
    @Test
    @DisplayName("승객별 필수 좌석 배정 누락 거부")
    void shouldRejectMissingPassengerAssignment() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        List.of(
                                new Passenger(1, "Kim", "Haneul"),
                                new Passenger(2, "Lee", "Bada")
                        ),
                        List.of(
                                new Leg(
                                        1001L,
                                        List.of(
                                                new Assignment(1, "12A")
                                        )
                                )
                        )
                )
        );
    }

    /**
     * 동일한 항공편을 여러 여행 구간에 중복 포함하는 요청을 거부한다.
     */
    @Test
    @DisplayName("동일 항공편 구간 중복 거부")
    void shouldRejectDuplicateFlightIds() {

        ReservationRequest request
                = createInitialRequest();

        Leg leg = request.legs().getFirst();

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        request.passengers(),
                        List.of(leg, leg)
                )
        );
    }

    /**
     * 승객 목록이 비어 있거나 NULL인 경우를 거부한다.
     */
    @Test
    @DisplayName("승객 목록 누락 및 빈 목록 거부")
    void shouldRejectMissingPassengerList() {

        ReservationRequest request
                = createInitialRequest();

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        null,
                        request.legs()
                )
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        List.of(),
                        request.legs()
                )
        );
    }

    /**
     * 목록 내부에 NULL 요소가 존재하는 경우를 거부한다.
     */
    @Test
    @DisplayName("예약 목록 내부 NULL 요소 거부")
    void shouldRejectNullListElements() {

        ReservationRequest request
                = createInitialRequest();

        List<Passenger> passengers = Arrays.asList(
                new Passenger(1, "Kim", "Haneul"),
                null
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        passengers,
                        request.legs()
                )
        );
    }

    /**
     * 프로젝트에서 허용하는 최대 예약 인원인 5명을 초과하는 요청을 거부한다.
     */
    @Test
    @DisplayName("최대 예약 인원 초과 거부")
    void shouldRejectTooManyPassengers() {

        List<Passenger> passengers = List.of(
                new Passenger(1, "Kim", "One"),
                new Passenger(2, "Kim", "Two"),
                new Passenger(3, "Kim", "Three"),
                new Passenger(4, "Kim", "Four"),
                new Passenger(5, "Kim", "Five"),
                new Passenger(6, "Kim", "Six")
        );

        ReservationRequest request
                = createInitialRequest();

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        passengers,
                        request.legs()
                )
        );
    }

    /**
     * 편도 및 왕복 범위를 초과하는 3개 이상의 여행 구간을 거부한다.
     */
    @Test
    @DisplayName("최대 항공편 구간 수 초과 거부")
    void shouldRejectTooManyLegs() {

        ReservationRequest request
                = createInitialRequest();

        List<Leg> legs = List.of(
                new Leg(
                        1001L,
                        List.of(new Assignment(1, "12A"))
                ),
                new Leg(
                        1002L,
                        List.of(new Assignment(1, "14A"))
                ),
                new Leg(
                        1003L,
                        List.of(new Assignment(1, "16A"))
                )
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        request.passengers(),
                        legs
                )
        );
    }

    /**
     * 0 이하의 항공편 ID를 거부하는지 검증한다.
     */
    @Test
    @DisplayName("잘못된 항공편 ID 거부")
    void shouldRejectInvalidFlightId() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new Leg(
                        0L,
                        List.of(new Assignment(1, "12A"))
                )
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new Leg(
                        -1L,
                        List.of(new Assignment(1, "12A"))
                )
        );
    }

    /**
     * Java long의 최대 양수 범위까지 DTO에서 항공편 ID로 표현할 수 있는지 검증한다.
     */
    @Test
    @DisplayName("Java long 양수 최대 항공편 ID 허용")
    void shouldAcceptMaximumPositiveLongFlightId() {

        Leg leg = new Leg(
                Long.MAX_VALUE,
                List.of(new Assignment(1, "12A"))
        );

        assertEquals(
                Long.MAX_VALUE,
                leg.flightId()
        );
    }

    /**
     * 잘못된 승객 식별 번호 및 이름을 거부한다.
     */
    @Test
    @DisplayName("잘못된 승객 정보 거부")
    void shouldRejectInvalidPassengerData() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new Passenger(0, "Kim", "Haneul")
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new Passenger(1, null, "Haneul")
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new Passenger(1, "Kim", "   ")
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new Passenger(
                        1,
                        "A".repeat(51),
                        "Haneul"
                )
        );
    }

    /**
     * 좌석 번호 누락 및 최대 길이 초과를 거부한다.
     */
    @Test
    @DisplayName("잘못된 좌석 번호 거부")
    void shouldRejectInvalidSeatNumber() {

        assertThrows(
                IllegalArgumentException.class,
                () -> new Assignment(0, "12A")
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new Assignment(1, null)
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new Assignment(1, "   ")
        );

        assertThrows(
                IllegalArgumentException.class,
                () -> new Assignment(1, "1234A")
        );
    }

    // ========================================================
    // 11. DTO 불변성 및 방어적 복사 테스트
    // ========================================================
    /**
     * ReservationRequest 생성 이후 원본 List가 변경되어도 기존 요청 데이터 및 해시가 변경되지 않아야 한다.
     */
    @Test
    @DisplayName("예약 요청 DTO 방어적 복사 검증")
    void shouldDefensivelyCopyRequestLists() {

        List<Passenger> passengers = new ArrayList<>();

        passengers.add(
                new Passenger(1, "Kim", "Haneul")
        );

        List<Assignment> assignments = new ArrayList<>();

        assignments.add(
                new Assignment(1, "12A")
        );

        List<Leg> legs = new ArrayList<>();

        legs.add(
                new Leg(1001L, assignments)
        );

        ReservationRequest request
                = new ReservationRequest(
                        1,
                        TEST_REQUEST_ID,
                        TEST_COGNITO_SUB,
                        null,
                        passengers,
                        legs
                );

        String originalHash
                = RequestHashUtils.generateHashHex(request);

        // 객체 생성 이후 원본 목록 변경
        passengers.clear();
        assignments.clear();
        legs.clear();

        // DTO 내부 목록은 기존 데이터를 유지해야 한다.
        assertEquals(1, request.passengers().size());
        assertEquals(1, request.legs().size());

        assertEquals(
                1,
                request.legs().getFirst().assignments().size()
        );

        // 원본 목록 변경 이후에도 기존 해시 유지
        assertEquals(
                originalHash,
                RequestHashUtils.generateHashHex(request)
        );
    }

    /**
     * DTO가 반환한 내부 목록을 직접 수정할 수 없는지 검증한다.
     */
    @Test
    @DisplayName("예약 요청 DTO 내부 목록 변경 방지")
    void shouldPreventModificationOfInternalLists() {

        ReservationRequest request
                = createInitialRequest();

        assertThrows(
                UnsupportedOperationException.class,
                () -> request.passengers().clear()
        );

        assertThrows(
                UnsupportedOperationException.class,
                () -> request.legs().clear()
        );

        assertThrows(
                UnsupportedOperationException.class,
                () -> request.legs()
                        .getFirst()
                        .assignments()
                        .clear()
        );
    }

    // ========================================================
    // 12. JSON 변환 이후 해시 일관성 테스트
    // ========================================================
    /**
     * Lambda 간 전달 또는 SQS 메시지 전달을 위해 JSON으로 변환했다가 복원한 경우에도 요청 해시가 유효한지 검증한다.
     */
    @Test
    @DisplayName("JSON 변환 이후 요청 해시 일관성 검증")
    void shouldPreserveHashAfterJsonRoundTrip() {

        ReservationRequest original
                = createSignedRequest(createInitialRequest());

        // SQS 전송과 동일한 방식으로 JSON 생성
        String json = JsonUtils.toJson(original);

        // Worker에서 수신한 것과 동일한 방식으로 복원
        ReservationRequest restored
                = JsonUtils.fromJson(
                        json,
                        ReservationRequest.class
                );

        // 원본 예약 요청 데이터 일치 확인
        assertEquals(original, restored);

        // JSON 변환 이후에도 해시 검증 성공
        assertTrue(
                RequestHashUtils.verifyHash(
                        restored,
                        restored.requestHash()
                )
        );
    }

    // ========================================================
    // 13. 테스트용 예약 요청 생성 메서드
    // ========================================================
    /**
     * 해시 생성 전 최초 예약 요청 객체 생성
     *
     * @return requestHash가 NULL인 예약 요청
     */
    private ReservationRequest createInitialRequest() {

        return createSinglePassengerRequest(
                TEST_COGNITO_SUB,
                "Kim",
                "Haneul",
                1001L,
                "12A"
        );
    }

    /**
     * 승객 1명의 편도 예약 요청 생성
     *
     * @param cognitoSub 예약 소유자 식별자
     * @param familyName 탑승객 성
     * @param givenName 탑승객 이름
     * @param flightId 항공편 ID
     * @param seatNo 좌석 번호
     * @return 최초 예약 요청 객체
     */
    private ReservationRequest createSinglePassengerRequest(
            String cognitoSub,
            String familyName,
            String givenName,
            long flightId,
            String seatNo) {

        return new ReservationRequest(
                1,
                TEST_REQUEST_ID,
                cognitoSub,
                null,
                List.of(
                        new Passenger(
                                1,
                                familyName,
                                givenName
                        )
                ),
                List.of(
                        new Leg(
                                flightId,
                                List.of(
                                        new Assignment(1, seatNo)
                                )
                        )
                )
        );
    }

    /**
     * 최초 예약 요청의 SHA-256 해시를 생성하고 해당 해시가 포함된 최종 예약 요청 객체를 반환한다.
     *
     * @param initialRequest 최초 예약 요청 객체
     * @return 요청 해시가 포함된 최종 예약 요청 객체
     */
    private ReservationRequest createSignedRequest(
            ReservationRequest initialRequest) {

        // 최초 예약 요청의 SHA-256 HEX 해시 생성
        String hash
                = RequestHashUtils.generateHashHex(initialRequest);

        // record는 불변 객체이므로 새로운 객체 생성
        return new ReservationRequest(
                initialRequest.schemaVersion(),
                initialRequest.requestId(),
                initialRequest.cognitoSub(),
                hash,
                initialRequest.passengers(),
                initialRequest.legs()
        );
    }
}
