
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

for command_name in java mvn; do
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

echo
echo "==> All deployment artifacts are ready:"
ls -lh "$BUILD_DIR"

echo
echo "Run Terraform from infra/aws:"
echo "  terraform plan"
