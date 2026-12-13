#!/usr/bin/env bash
# DB initialization files only; Terraform creates build/db-init.zip.
set -euo pipefail
cd "$(dirname "$0")"
repo_root=$(pwd -P)
PYTHON=${PYTHON:-python3}
for bin in "$PYTHON" curl; do
  command -v "$bin" >/dev/null || { echo "Required tool not found: $bin" >&2; exit 1; }
done

mkdir -p build
tmp=$(mktemp -d "$repo_root/build/.db-init.XXXXXX")
cleanup() {
  # Only remove the temporary directory created inside this repository.
  case "$tmp" in
    "$repo_root"/build/.db-init.*) rm -rf -- "$tmp" ;;
    *) echo "Refusing cleanup outside the build directory" >&2; return 1 ;;
  esac
}
trap cleanup EXIT

"$PYTHON" -m pip install --no-compile --target "$tmp/package" \
  'PyMySQL==1.1.2' 'sqlparse==0.5.5' 'boto3==1.42.8' 'botocore==1.42.97'
cp app/db-init/handler.py "$tmp/package/"
cp -R app/db-init/grants "$tmp/package/"
cp schema.sql flight-seed.sql "$tmp/package/"
curl -fsS --retry 3 https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem \
  -o "$tmp/package/rds-global-bundle.pem"
(
  cd "$tmp/package"
  "$PYTHON" -B -c "import handler, ssl; ssl.create_default_context(cafile='rds-global-bundle.pem')"
)

# Keep the previous successful package until all preparation steps succeed.
if [[ -e build/db-init ]]; then mv build/db-init "$tmp/previous"; fi
mv "$tmp/package" build/db-init
echo "Prepared build/db-init. Terraform will create build/db-init.zip."
