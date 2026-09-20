#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 07 - Backup: PostgreSQL dump + content store + configuration/keystore.
#   ./scripts/07-backup.sh            # online (no downtime)
#   ./scripts/07-backup.sh --offline  # stop the repository for a consistent copy
#
# The Elasticsearch index is NOT backed up: it is rebuilt from the repository
# (batch-indexing). Backing up DB + alf_data + keystore is the source of truth.
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_env POSTGRES_DB POSTGRES_USER
BACKUP_DIR="${BACKUP_DIR:-./backups}"
RETENTION="${BACKUP_RETENTION_DAYS:-14}"
STAMP="$(date +%Y%m%d-%H%M%S)"
DEST="${BACKUP_DIR}/${STAMP}"
ALFDATA_VOL="${COMPOSE_PROJECT_NAME}_alfdata"

OFFLINE=false
[[ "${1:-}" == "--offline" ]] && OFFLINE=true

mkdir -p "$DEST"
log "Backup destination: $DEST"

STARTED=false
if $OFFLINE; then
  log "Stopping the repository for a consistent backup ..."
  dc stop alfresco share content-app control-center >/dev/null
  STARTED=true
fi

cleanup() {
  if $STARTED; then
    log "Restarting the stack ..."
    dc start alfresco share content-app control-center >/dev/null || true
  fi
}
trap cleanup EXIT

# --- 1. Database -------------------------------------------------------------
log "Dumping PostgreSQL ..."
dc exec -T postgres pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc > "$DEST/${POSTGRES_DB}.dump"
[[ -s "$DEST/${POSTGRES_DB}.dump" ]] || die "pg_dump produced an empty file."

# --- 2. Content store --------------------------------------------------------
log "Archiving content store (volume ${ALFDATA_VOL}) ..."
docker run --rm \
  -v "${ALFDATA_VOL}":/data:ro \
  -v "$(cd "$DEST" && pwd)":/backup \
  alpine:3.20 tar czf /backup/alf_data.tar.gz -C /data .

# --- 3. Configuration (keystore + extensions) --------------------------------
log "Archiving configuration ..."
tar czf "$DEST/config.tar.gz" \
  -C "$ROOT_DIR" \
  config .env.example

# --- 4. Secrets (.env) -------------------------------------------------------
if [[ -f .env ]]; then
  log "Copying .env (contains secrets - store this backup securely) ..."
  cp .env "$DEST/env.backup"
  chmod 600 "$DEST/env.backup"
fi

# --- 5. Manifest -------------------------------------------------------------
{
  echo "date=${STAMP}"
  echo "hostname=$(hostname)"
  echo "project=${COMPOSE_PROJECT_NAME}"
  echo "alfresco_tag=${ALFRESCO_TAG:-}"
  echo "postgres_tag=${POSTGRES_TAG:-}"
} > "$DEST/MANIFEST.txt"

# --- 6. Retention ------------------------------------------------------------
if [[ "$RETENTION" =~ ^[0-9]+$ ]] && [[ "$RETENTION" -gt 0 ]]; then
  log "Pruning backups older than ${RETENTION} days ..."
  find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d -mtime "+${RETENTION}" -exec rm -rf {} + 2>/dev/null || true
fi

log "Backup complete: $DEST"
du -sh "$DEST"/* 2>/dev/null || true
