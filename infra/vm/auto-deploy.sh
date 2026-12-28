#!/usr/bin/env bash
# Automatically deploys new commits from err0r4o4-dev/BreakScamWakeUp develop
# once CI has published the backend image to GHCR.
set -euo pipefail
umask 077
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
cd -- "$(dirname -- "${BASH_SOURCE[0]}")"

REPO="err0r4o4-dev/BreakScamWakeUp"
BRANCH="develop"
API_IMAGE_REPO="ghcr.io/err0r4o4-dev/breakscamwakeup-api"
LOG_FILE="$PWD/auto-deploy.log"
FAILED_FILE="$PWD/.auto-deploy.failed"

log() {
  printf '%s [auto-deploy] %s\n' "$(date -Is)" "$*"
}

rotate_log() {
  if [ -f "$LOG_FILE" ]; then
    local size
    size=$(stat -c %s "$LOG_FILE" 2>/dev/null || echo 0)
    if [ "$size" -gt 2097152 ]; then
      mv -f -- "$LOG_FILE" "${LOG_FILE}.1"
    fi
  fi
}

# Prevent overlapping runs from cron.
exec 7> .auto-deploy.lock
flock -n 7 || exit 0
rm -rf -- .sync.??????

rotate_log

remote_commit=$(git ls-remote --exit-code "https://github.com/${REPO}.git" "refs/heads/${BRANCH}" 2>/dev/null | awk 'NR==1 {print $1}' || true)
if ! [[ $remote_commit =~ ^[0-9a-f]{40}$ ]]; then
  exit 0
fi

[ -e release.env ] || : > release.env
current_commit=$(sed -n 's/^BREAKSCAM_COMMIT=//p' release.env)
release_worked=$(sed -n 's/^BREAKSCAM_RELEASE_WORKED=//p' release.env)

if [ "$remote_commit" = "$current_commit" ] && [ "$release_worked" = "1" ]; then
  exit 0
fi

# Skip a commit that already failed deploy.sh until a newer commit lands on develop
# (or .auto-deploy.failed is removed manually).
if [ -f "$FAILED_FILE" ] && [ "$(cat "$FAILED_FILE")" = "$remote_commit" ]; then
  exit 0
fi

# CI builds and pushes the image only after backend checks pass on develop.
if ! docker manifest inspect "${API_IMAGE_REPO}:${remote_commit}" >/dev/null 2>&1; then
  exit 0
fi

sync_vm_files() {
  local commit=$1
  local tmpdir
  tmpdir=$(mktemp -d "$PWD/.sync.XXXXXX") || return 1
  mkdir -p "$tmpdir/docs" "$PWD/docs"
  chmod 755 "$PWD/docs"

  local files=(
    "infra/vm/compose.yaml:compose.yaml:600"
    "infra/vm/deploy.sh:deploy.sh:700"
    "infra/vm/auto-deploy.sh:auto-deploy.sh:700"
    "docs/openapi.yaml:docs/openapi.yaml:644"
    "docs/openapi.en.yaml:docs/openapi.en.yaml:644"
  )

  local entry src dst mode
  for entry in "${files[@]}"; do
    IFS=: read -r src dst mode <<< "$entry"
    if ! curl --fail --silent --show-error --location --max-time 30 \
      -o "$tmpdir/$dst" \
      "https://raw.githubusercontent.com/${REPO}/${commit}/${src}"; then
      rm -rf -- "$tmpdir"
      return 1
    fi
    if [ ! -s "$tmpdir/$dst" ]; then
      rm -rf -- "$tmpdir"
      return 1
    fi
    if [[ $dst == *.sh ]] && ! bash -n "$tmpdir/$dst"; then
      rm -rf -- "$tmpdir"
      return 1
    fi
  done

  for entry in "${files[@]}"; do
    IFS=: read -r src dst mode <<< "$entry"
    if [ ! -e "$dst" ] || ! cmp -s "$tmpdir/$dst" "$dst"; then
      if ! install -m "$mode" "$tmpdir/$dst" "$dst"; then
        rm -rf -- "$tmpdir"
        return 1
      fi
      log "updated $dst from $commit"
    else
      chmod "$mode" "$dst"
    fi
  done

  rm -rf -- "$tmpdir"
  return 0
}

prune_old_images() {
  local keep_cur keep_prev img tag
  keep_cur=$(sed -n 's/^BREAKSCAM_COMMIT=//p' release.env)
  keep_prev=$(sed -n 's/^BREAKSCAM_PREVIOUS_COMMIT=//p' release.env)

  while IFS= read -r img; do
    [ -n "$img" ] || continue
    tag="${img##*:}"
    if [ "$tag" != "$keep_cur" ] && [ "$tag" != "$keep_prev" ] && [ "$tag" != "<none>" ]; then
      if docker image rm "$img" >/dev/null 2>&1; then
        log "removed old image $img"
      fi
    fi
  done < <(docker image ls --format '{{.Repository}}:{{.Tag}}' "$API_IMAGE_REPO")
}

log "new commit ready on ${BRANCH}: $remote_commit (current: ${current_commit:-none})"

if ! sync_vm_files "$remote_commit"; then
  log "ERROR: failed to sync VM files for $remote_commit; will retry on next run"
  exit 1
fi

if ./deploy.sh "$remote_commit"; then
  rm -f -- "$FAILED_FILE"
  prune_old_images
  log "successfully deployed $remote_commit"
else
  printf '%s\n' "$remote_commit" > "$FAILED_FILE"
  log "ERROR: deploy.sh failed for $remote_commit (recorded in .auto-deploy.failed to prevent retry loop)"
  exit 1
fi
