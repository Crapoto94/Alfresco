#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 08 - Restore from a backup produced by scripts/07-backup.sh.
#   ./scripts/08-restore.sh backups/20260101-120000
#
# This DESTROYS the current database and content store.
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

SRC="${1:-}"
[[ -n "$SRC" && -d "$SRC" ]] || die "Usage: $0 <backup-directory>"
[[ -s "$SRC/${POSTGRES_DB}.dump" ]] || die "Missing DB dump: $SRC/${POSTGRES_DB}.dump"
[[ -s "$SRC/alf_data.tar.gz" ]] || die "Missing content store archive: $SRC/alf_data.tar.gz"

require_env POSTGRES_DB POSTGRES_USER
ALFDATA_VOL="${COMPOSE_PROJECT_NAME}_alfdata"

warn "This will overwrite the current database and content store with:"
warn "  $SRC"
confirm "Continue?" || die "Aborted."

log "Stopping application containers (keeping data stores) ..."
dc stop alfresco share content-app control-center >/dev/null

# --- 1. Database -------------------------------------------------------------
log "Restoring PostgreSQL ..."
dc exec -T postgres psql -U "$POSTGRES_USER" -d postgres -v ON_ERROR_STOP=1 \
  -c "DROP DATABASE IF EXISTS ${POSTGRES_DB} WITH (FORCE);" \
  -c "CREATE DATABASE ${POSTGRES_DB} OWNER ${POSTGRES_USER};"
dc exec -T postgres pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" --no-owner < "$SRC/${POSTGRES_DB}.dump"

# --- 2. Content store --------------------------------------------------------
log "Restoring content store (volume ${ALFDATA_VOL}) ..."
docker run --rm \
  -v "${ALFDATA_VOL}":/data \
  -v "$(cd "$SRC" && pwd)":/backup:ro \
  alpine:3.20 sh -c "rm -rf /data/* /data/..?* /data/.[!.]* 2>/dev/null; tar xzf /backup/alf_data.tar.gz -C /data"

# --- 3. Start -----------------------------------------------------------------
log "Starting the stack ..."
dc up -d

log "Restore complete. The repository must reindex; follow progress with:"
log "  docker compose logs -f batch-indexing alfresco"
