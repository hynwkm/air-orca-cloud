#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/app"
BUILD_DIR="$ROOT_DIR/build"

FUNCTIONS=(
    create_reservation
    search_flights
    process_reservation
    get_seat_availability
    handle_payment
)

for command_name in java mvn javac jar; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
        echo "ERROR: Required command not found: $command_name" >&2
        exit 1
    fi
done

mkdir -p "$BUILD_DIR"

build_maven_project() {
    local project="$1"
    local pom="$APP_DIR/$project/source/pom.xml"

    if [[ ! -f "$pom" ]]; then
        echo "ERROR: Maven project not found: $pom" >&2
        exit 1
    fi

    echo
    echo "==> Building $project"
    mvn -f "$pom" clean install
}

build_pre_sign_up() {
    local src_dir="$APP_DIR/pre-sign-up"
    local class_dir="$BUILD_DIR/pre-sign-up-classes"
    local jar_file="$BUILD_DIR/pre-sign-up.jar"
    local source_file="$src_dir/PreSignUpHandler.java"

    if [[ ! -f "$source_file" ]]; then
        echo "ERROR: PreSignUpHandler.java not found: $source_file" >&2
        exit 1
    fi

    echo
    echo "==> Building pre-sign-up"

    rm -rf "$class_dir"
    mkdir -p "$class_dir"

    javac --release 21 \
        -encoding UTF-8 \
        -d "$class_dir" \
        "$source_file"

    jar cf "$jar_file" -C "$class_dir" .

    echo "    Created: $jar_file"
}

# Build the shared Lambda layer.
build_maven_project layer

LAYER_PACKAGE="$BUILD_DIR/common-layer.zip"

if [[ ! -f "$LAYER_PACKAGE" ]]; then
    echo "ERROR: Expected layer ZIP was not produced: $LAYER_PACKAGE" >&2
    exit 1
fi

echo "    Created: $LAYER_PACKAGE"

# Build Lambda functions.
for project in "${FUNCTIONS[@]}"; do
    build_maven_project "$project"

    OUTPUT_NAME="${project//_/-}.jar"
    OUTPUT_FILE="$BUILD_DIR/$OUTPUT_NAME"

    if [[ ! -f "$OUTPUT_FILE" ]]; then
        echo "ERROR: Expected JAR was not produced: $OUTPUT_FILE" >&2
        exit 1
    fi

    echo "    Created: $OUTPUT_FILE"
done

# Build the Cognito Pre Sign-up Lambda.
build_pre_sign_up

echo
echo "==> All deployment artifacts are ready:"
ls -lh "$BUILD_DIR"

echo
echo "Run Terraform from infra/aws:"
echo "  terraform plan"