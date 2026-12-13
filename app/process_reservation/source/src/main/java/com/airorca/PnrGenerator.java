/* 영문 대문자와 숫자로 구성된 6자리 고객 예약번호(PNR)를 생성하는 클래스 */

package com.airorca;

import java.security.SecureRandom;

/**
 * ============================================================
 * Air Orca - PNR Generator
 * ============================================================
 *
 * 역할:
 * - 신규 예약 원장에 사용할 6자리 PNR 후보 생성
 * - reservation.pnr의 CHAR(6) 및 ReservationResult의 검증 규격 준수
 *
 * 구현 정책:
 * - Java 기본 라이브러리인 SecureRandom 사용
 * - 영문 대문자(A~Z)와 숫자(0~9)만 사용
 * - DB 조회, 예약 데이터 저장 및 트랜잭션 관리는 수행하지 않음
 * - 최종 중복 방지는 DB의 UNIQUE 제약조건으로 보장
 */
public final class PnrGenerator {

    // ========================================================
    // 1. PNR 생성 기본 설정
    // ========================================================

    // reservation.pnr의 CHAR(6) 규격에 맞춘 예약번호 길이
    private static final int PNR_LENGTH = 6;

    // 기존 ReservationResult의 [A-Z0-9]{6} 검증 규격에 맞춘 문자 집합
    private static final String CHARACTERS =
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";

    // Lambda 실행 환경에서 난수 생성기를 재사용한다.
    // SecureRandom은 여러 스레드에서 안전하게 사용할 수 있다.
    private static final SecureRandom RANDOM = new SecureRandom();


    // ========================================================
    // 2. 인스턴스 생성 제한
    // ========================================================

    // 정적 메서드만 제공하는 유틸리티 클래스이므로 객체 생성을 제한한다.
    private PnrGenerator() {
    }


    // ========================================================
    // 3. 예약번호 생성
    // ========================================================

    /**
     * 영문 대문자 및 숫자로 구성된 6자리 PNR 후보를 생성한다.
     *
     * 생성된 번호가 DB에 이미 존재할 수 있으므로,
     * Repository의 INSERT 및 UNIQUE 제약조건을 통해 중복 여부를 확인한다.
     * PNR 중복이 확인되면 호출부에서 새로운 후보를 생성한다.
     *
     * @return 6자리 PNR 후보 문자열
     */
    public static String generate() {

        // 고정 길이 문자 배열을 생성한다.
        char[] pnr = new char[PNR_LENGTH];

        // 각 위치에 문자 집합의 문자 하나를 무작위로 선택한다.
        for (int i = 0; i < PNR_LENGTH; i++) {

            // 0부터 문자 집합의 길이 - 1까지 균등하게 선택한다.
            int index = RANDOM.nextInt(CHARACTERS.length());

            // 선택한 문자를 해당 위치에 저장한다.
            pnr[i] = CHARACTERS.charAt(index);
        }

        // 완성된 문자 배열을 문자열로 변환하여 반환한다.
        return new String(pnr);
    }
}