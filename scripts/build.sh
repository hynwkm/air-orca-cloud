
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

# Build the Python DB initialization Lambda.
build_db_init() (
    local python="${PYTHON:-python3}"
    local tmp

    for command_name in "$python" curl; do
        if ! command -v "$command_name" >/dev/null 2>&1; then
            echo "ERROR: Required command not found: $command_name" >&2
            exit 1
        fi
    done

    for file in \
        "$APP_DIR/db-init/handler.py" \
        "$ROOT_DIR/schema.sql" \
        "$ROOT_DIR/seed.sql"
    do
        if [[ ! -f "$file" ]]; then
            echo "ERROR: Required DB initialization file not found: $file" >&2
            exit 1
        fi
    done

    if [[ ! -d "$APP_DIR/db-init/grants" ]]; then
        echo "ERROR: DB initialization grants directory not found" >&2
        exit 1
    fi

    echo
    echo "==> Building db-init"

    tmp=$(mktemp -d "$BUILD_DIR/.db-init.XXXXXX")
    # Called indirectly by the EXIT trap.
    # shellcheck disable=SC2329
    cleanup() {
        case "$tmp" in
            "$BUILD_DIR"/.db-init.*)
                rm -rf -- "$tmp"
                ;;
            *)
                echo "ERROR: Refusing cleanup outside build directory" >&2
                return 1
                ;;
        esac
    }

    trap cleanup EXIT

    # Install Python dependencies into the deployment package.
    "$python" -m pip install --no-compile --target "$tmp/package" \
        'PyMySQL==1.1.2' \
        'sqlparse==0.5.5' \
        'boto3==1.42.8' \
        'botocore==1.42.97'

    # Copy the Lambda handler and database initialization files.
    cp "$APP_DIR/db-init/handler.py" "$tmp/package/"
    cp -R "$APP_DIR/db-init/grants" "$tmp/package/"
    cp "$ROOT_DIR/schema.sql" "$ROOT_DIR/seed.sql" "$tmp/package/"

    # Download the Amazon RDS CA certificate bundle.
    curl -fsS --retry 3 \
        https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem \
        -o "$tmp/package/rds-global-bundle.pem"

    # Validate the handler import and RDS CA certificate.
    (
        cd "$tmp/package"
        "$python" -B -c \
            "import handler, ssl; ssl.create_default_context(cafile='rds-global-bundle.pem')"
    )

    # Preserve the previous package until the new package is ready.
    if [[ -e "$BUILD_DIR/db-init" ]]; then
        mv "$BUILD_DIR/db-init" "$tmp/previous"
    fi

    if ! mv "$tmp/package" "$BUILD_DIR/db-init"; then
        if [[ -e "$tmp/previous" ]]; then
            mv "$tmp/previous" "$BUILD_DIR/db-init"
        fi
        echo "ERROR: Failed to install DB initialization package" >&2
        exit 1
    fi

    echo "    Created: $BUILD_DIR/db-init"
)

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

# Build the Python DB initialization Lambda.
build_db_init

echo
echo "==> All deployment artifacts are ready:"
ls -lh "$BUILD_DIR"

echo
echo "Run Terraform from infra/aws:"
echo "  terraform plan"
