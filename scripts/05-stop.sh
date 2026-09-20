#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 05 - Stop the Alfresco stack (data volumes are preserved).
#   ./scripts/05-stop.sh             # stop and remove containers
#   ./scripts/05-stop.sh --volumes   # ALSO DELETE DATA (dangerous)
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

if [[ "${1:-}" == "--volumes" ]]; then
  warn "This will DESTROY all Alfresco data (database, content store, index)."
  confirm "Are you absolutely sure?" || die "Aborted."
  dc down --volumes --remove-orphans
  log "Stack stopped and volumes removed."
else
  dc down --remove-orphans
  log "Stack stopped. Data volumes were kept."
fi
