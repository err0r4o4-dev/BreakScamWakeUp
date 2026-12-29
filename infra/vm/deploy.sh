#!/usr/bin/env bash
# Releases one develop commit on the VM, or undoes the last release.
set -euo pipefail
umask 077
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

fail() { echo "deploy: $1" >&2; exit 1; }
step() { echo "deploy: $1"; }

if [ $# -ne 1 ] || { [ "$1" != --undo ] && ! [[ $1 =~ ^[0-9a-f]{40}$ ]]; }; then
  echo 'usage: deploy.sh <40-character commit> | deploy.sh --undo' >&2
  exit 2
fi

exec 9> .deploy.lock
flock -n 9 || fail 'another deploy is running'

GHCR_IMAGE="ghcr.io/err0r4o4-dev/breakscamwakeup-api"

[ -e release.env ] || : > release.env
current=$(sed -n 's/^BREAKSCAM_COMMIT=//p' release.env)
previous=$(sed -n 's/^BREAKSCAM_PREVIOUS_COMMIT=//p' release.env)
worked=$(sed -n 's/^BREAKSCAM_RELEASE_WORKED=//p' release.env)

# The commit in the environment wins over release.env, which still names the running release.
compose() {
  BREAKSCAM_API_IMAGE=$image BREAKSCAM_COMMIT=$commit \
    docker compose -f compose.yaml --env-file .env --env-file release.env "$@"
}

# Reads one setting without executing .env or printing secrets.
setting() {
  local value
  value=$(sed -n "s/^$1=//p" .env | tail -n 1 | tr -d "\"'\r")
  echo "${value:-$2}"
}

record() {
  printf 'BREAKSCAM_API_IMAGE=%s\nBREAKSCAM_COMMIT=%s\nBREAKSCAM_PREVIOUS_COMMIT=%s\nBREAKSCAM_RELEASE_WORKED=%s\n' \
    "$1" "$2" "$3" "$4" > release.env.new
  mv -- release.env.new release.env
}

wait_ready() {
  local deadline=$((SECONDS + ${DEPLOY_WAIT_SECONDS:-60}))
  until [ "$(curl --silent --max-time 5 --output /dev/null --write-out '%{http_code}' "$1/readyz")" = 200 ]; do
    [ "$SECONDS" -lt "$deadline" ] || return 1
    sleep 1
  done
}

wait_api() { wait_ready "http://127.0.0.1:$(setting BREAKSCAM_API_PORT 8300)"; }

wait_public() {
  local public_url
  public_url=$(setting PUBLIC_API_URL '')
  if [ "${DEPLOY_SKIP_PUBLIC_CHECK:-}" = 1 ] || [ -z "$public_url" ]; then
    return 0
  fi
  wait_ready "${public_url%/}"
}

# The api container runs as non-root UID 10001 and reads bind-mounted /docs/openapi*.yaml.
fix_docs_perms() {
  if [ -d docs ]; then
    chmod 755 docs
    local f
    for f in docs/openapi.yaml docs/openapi.en.yaml; do
      [ -f "$f" ] && chmod 644 "$f"
    done
  fi
}

if [ "$1" = --undo ]; then
  [ -n "$previous" ] || fail 'no previous release is recorded'
  commit=$previous
  image=$GHCR_IMAGE
  [ "$commit" != local ] || image="breakscamwakeup-api"
  step "undoing $current, back to $previous"
  step 'this does not undo a database migration'
  if [ "$image" = "$GHCR_IMAGE" ]; then
    compose pull --quiet --policy missing api
  fi
  fix_docs_perms
  compose up -d --no-deps api
  [ "$worked" = 1 ] || current=
  record "$image" "$previous" "$current" 1
  hint='Check logs with: docker logs breakscamwakeup-dev-api-1'
  [ -z "$current" ] || hint="$hint. Do not repeat --undo, it would go back to $current"
  wait_api || fail "the API is not ready. $hint"
  wait_public || fail "the public URL is not ready. $hint"
  step "running $previous"
  exit 0
fi

commit=$1
image=$GHCR_IMAGE
[ "$commit" = "$current" ] || [ "$worked" != 1 ] || previous=$current
if [ -n "$previous" ]; then hint='To go back, run: ./deploy.sh --undo'; else hint='There is no earlier release to go back to.'; fi

step "releasing $commit"
compose pull --quiet api
compose up -d --wait --no-recreate postgres redis
compose up -d --no-recreate livekit

compose --profile tools run --rm --no-deps migrate || fail 'the migration failed. The API was not replaced'

# Recorded before replacing api so --undo works from here on.
record "$image" "$commit" "$previous" ''
fix_docs_perms
compose up -d --no-deps api || fail "the API could not be started. $hint"
wait_api || fail "the API is not ready. $hint"
wait_public || fail "the public URL is not ready. $hint"
record "$image" "$commit" "$previous" 1
step "running $commit"
