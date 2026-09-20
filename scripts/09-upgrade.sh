#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 09 - Upgrade the stack to new image versions.
#   ./scripts/09-upgrade.sh
#
# Procedure:
#   1. take an offline backup
#   2. pull the images referenced in .env
#   3. recreate changed containers
# Update the *_TAG variables in .env first (after reading the release notes).
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

log "Step 1/3 - backup"
"$ROOT_DIR/scripts/07-backup.sh" --offline

log "Step 2/3 - pull images"
"$ROOT_DIR/scripts/03-pull-images.sh"

log "Step 3/3 - recreate services"
dc up -d

log "Upgrade finished. Verify:"
log "  ./scripts/06-status.sh"
log "  docker compose logs -f alfresco"
