#!/usr/bin/env bash

# 오류 발생 시 스크립트 즉시 종료
set -euo pipefail

# 프로젝트 최상위 디렉터리 경로 설정
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"

# Java 소스 파일 경로
SRC_DIR="$ROOT_DIR/app/pre-sign-up"

# 기존 build 폴더 경로
BUILD_DIR="$ROOT_DIR/build"

# 컴파일된 클래스 파일 저장 경로
CLASS_DIR="$BUILD_DIR/pre-sign-up-classes"

# 최종 JAR 파일 경로
JAR_FILE="$BUILD_DIR/pre-sign-up.jar"

# 클래스 파일 저장 디렉터리 생성
mkdir -p "$CLASS_DIR"

# Java 소스 코드 컴파일
echo "Compiling PreSignUpHandler.java..."

javac --release 21 \
    -encoding UTF-8 \
    -d "$CLASS_DIR" \
    "$SRC_DIR/PreSignUpHandler.java"

# 컴파일된 클래스 파일을 JAR로 패키징
echo "Creating pre-sign-up.jar..."

jar cf "$JAR_FILE" \
    -C "$CLASS_DIR" .

# 빌드 완료 메시지 출력
echo "Build completed: $JAR_FILE"