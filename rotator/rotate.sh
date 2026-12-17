#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SECRETS_DIR="$ROOT/secrets"
LOG_FILE="$ROOT/logs/rotations.log"
LABEL_KEY="secrets"
APP_URL="http://127.0.0.1:18082"

log() { echo "[$(date -u +%FT%TZ)] $*" | tee -a "$LOG_FILE"; }

version_of() {
  printf '%s' "$(cat "$1")" | sha256sum | cut -c1-8
}

find_consumers() {
  docker ps --filter "label=${LABEL_KEY}=$1" --format '{{.Names}}'
}

wait_healthy() {
  for _ in $(seq 1 20); do
    if curl -fsS "$APP_URL/health" >/dev/null 2>&1; then
      return 0
    fi
    sleep 0.5
  done
  return 1
}

whoami_version() {
  curl -fsS "$APP_URL/whoami" | python3 -c 'import sys,json;print(json.load(sys.stdin)["secret_version"])'
}

cmd_rotate() {
  local name="$1"
  local cur="$SECRETS_DIR/$name"
  local prev="$SECRETS_DIR/$name.prev"

  [[ -f "$cur" ]] || { log "ERROR: secret $name not found"; exit 1; }

  local old_ver new_val new_ver
  old_ver="$(version_of "$cur")"
  cp "$cur" "$prev"

  new_val="$(openssl rand -hex 16)"
  echo "$new_val" > "$cur"
  new_ver="$(version_of "$cur")"
  log "rotate $name: $old_ver -> $new_ver"

  local consumers
  consumers="$(find_consumers "$name")"
  [[ -n "$consumers" ]] || { log "ERROR: no consumers with label ${LABEL_KEY}=$name"; exit 1; }

  for c in $consumers; do
    log "recreate $c"
    (cd "$ROOT" && docker compose up -d --force-recreate app-api >/dev/null)
    if ! wait_healthy; then
      log "ERROR: $c not healthy after recreate, rolling back"
      cp "$prev" "$cur"
      (cd "$ROOT" && docker compose up -d --force-recreate app-api >/dev/null)
      log "rolled back $name to $old_ver"
      exit 1
    fi
    local seen
    seen="$(whoami_version)"
    if [[ "$seen" != "$new_ver" ]]; then
      log "ERROR: $c reports $seen, expected $new_ver — rolling back"
      cp "$prev" "$cur"
      (cd "$ROOT" && docker compose up -d --force-recreate app-api >/dev/null)
      log "rolled back $name to $old_ver"
      exit 1
    fi
    log "$c OK ($seen)"
  done
  log "rotate $name: SUCCESS"
}

cmd_rollback() {
  local name="$1"
  local cur="$SECRETS_DIR/$name"
  local prev="$SECRETS_DIR/$name.prev"
  [[ -f "$prev" ]] || { log "ERROR: no previous version for $name"; exit 1; }
  cp "$prev" "$cur"
  (cd "$ROOT" && docker compose up -d --force-recreate app-api >/dev/null)
  wait_healthy || { log "ERROR: not healthy after rollback"; exit 1; }
  log "rollback $name: SUCCESS ($(whoami_version))"
}

cmd_status() {
  local name="${1:-db_password}"
  local cur="$SECRETS_DIR/$name"
  echo "file version: $(version_of "$cur")"
  echo "app  version: $(whoami_version)"
  docker ps --filter "label=${LABEL_KEY}=$name" --format 'consumer: {{.Names}} ({{.Status}})'
}

case "${1:-}" in
  rotate)   cmd_rotate "${2:-db_password}" ;;
  rollback) cmd_rollback "${2:-db_password}" ;;
  status)   cmd_status "${2:-db_password}" ;;
  *) echo "usage: $0 {rotate|rollback|status} [secret_name]"; exit 1 ;;
esac
