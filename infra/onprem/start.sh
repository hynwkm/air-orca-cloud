#!/usr/bin/env bash
# Air Orca | 온프레미스 DB → WAS → WEB 순차 실행
set -Eeuo pipefail
umask 077
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RAID=/srv/mysql-data
WAS_IMAGE=airorca-was:1.0
WEB_URL="${WEB_URL:-http://172.16.10.100}"
PREPARE=0
STAGE=preflight
TEMP_FILE=''
log() { printf '[%s] %s\n' "$(date '+%F %T')" "$*"; }
fail() { log "ERROR: $*" >&2; exit 1; }
cleanup() { if [[ -n "$TEMP_FILE" ]]; then rm -f -- "$TEMP_FILE"; fi; }
trap cleanup EXIT
trap 'rc=$?; log "ERROR: 단계=$STAGE, 줄=$LINENO, 종료코드=$rc" >&2; exit "$rc"' ERR

# --prepare: 최초 이미지 다운로드/빌드가 필요한 경우에만 사용.
# 기본 실행은 로컬 이미지만 사용하므로 AWS/인터넷 단절에도 대응 가능.
case "${1:-}" in
  '') ;;
  --prepare) PREPARE=1 ;;
  *) fail "사용법: $0 [--prepare]" ;;
esac
[[ $# -le 1 ]] || fail '인자가 너무 많습니다.'
[[ $EUID -eq 0 ]] || fail 'sudo bash start.sh 로 실행하세요.'
cd "$ROOT"

# 동일 스크립트의 동시 실행 방지 (별도 수동 Compose 명령까지 막지는 않음).
for cmd in docker mountpoint findmnt flock curl setfacl timeout; do
  command -v "$cmd" >/dev/null || fail "필수 명령 누락: $cmd"
done
exec 9>/run/lock/airorca-start.lock
flock -n 9 || fail '다른 start.sh가 실행 중입니다.'

# RAID 미마운트 시 OS 디스크에 신규 DB가 생성되는 상황 방지.
mountpoint -q "$RAID" || fail "$RAID 마운트 필요"
findmnt -n -o SOURCE,FSTYPE,TARGET --mountpoint "$RAID"
docker info >/dev/null || fail 'Docker Engine을 먼저 실행하세요.'
docker compose version
compose_help=$(docker compose up --help)
[[ "$compose_help" == *--wait-timeout* ]] || fail 'Compose --wait-timeout 지원 버전 필요'

# 각 Compose의 .env와 상대 경로를 해당 디렉터리 기준으로 해석.
dc() { local tier=$1; shift; (cd "$ROOT/$tier" && docker compose -f compose.yml "$@"); }
for tier in db was web; do
  [[ -f "$ROOT/$tier/compose.yml" ]] || fail "$tier/compose.yml 누락"
  dc "$tier" config --quiet
done

# DB Secrets는 기존 파일만 사용하며 값을 변경하거나 출력하지 않음.
for name in mysql_root db_auditor db_moniter web_reader; do
  [[ -s "$ROOT/db/secrets/${name}_password.txt" ]] || fail "DB Secret 누락: ${name}_password.txt"
done

STAGE=networks
# 외부 공유 네트워크: 없을 때만 생성, 기존 네트워크 재사용.
for net in db-network web-network; do
  if ! docker network inspect "$net" >/dev/null 2>&1; then
    docker network create --driver bridge "$net" >/dev/null
  fi
  [[ $(docker network inspect -f '{{.Driver}}' "$net") == bridge ]] || fail "$net: bridge 네트워크 아님"
  log "Network OK: $net"
done

STAGE=images
if (( PREPARE )); then
  dc db pull
  dc was build was
  dc web pull
fi
# 서비스 구동 전에 필요한 이미지가 모두 로컬에 존재하는지 점검.
for tier in db was web; do
  images=$(dc "$tier" config --images)
  [[ -n "$images" ]] || fail "$tier 이미지 설정 누락"
  while IFS= read -r img; do
    [[ -z "$img" ]] || docker image inspect "$img" >/dev/null || fail "이미지 누락: $img (온라인에서 --prepare 실행)"
  done <<< "$images"
done
docker image inspect "$WAS_IMAGE" >/dev/null || fail "$WAS_IMAGE 누락"

STAGE=secrets
# WAS는 UID/GID 10001 사용. 기존 해시/세션 키를 유지한다.
SECRET_DIR="$ROOT/was/secrets"
install -d -m 700 "$SECRET_DIR"
# 신규 직원 비밀번호는 터미널에서 입력 (시연 계정이면 기존 지정값 입력).
# 평문을 스크립트나 Docker 명령 인수에 저장하지 않는다.
make_secret() {
  local path=$1 code=$2
  shift 2
  [[ ! -e "$path" || -s "$path" ]] || fail "빈 Secret 파일: $path"
  [[ ! -L "$path" ]] || fail "Secret 심볼릭 링크 금지: $path"
  if [[ ! -e "$path" ]]; then
    TEMP_FILE=$(mktemp "$SECRET_DIR/.secret.XXXXXX")
    docker run --rm -i --pull never --network none --entrypoint python "$WAS_IMAGE" -c "$code" "$@" > "$TEMP_FILE"
    [[ -s "$TEMP_FILE" ]] || fail "Secret 생성 실패: $path"