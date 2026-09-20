#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 04 - Start the Alfresco stack.
#   ./scripts/04-start.sh              # core services
#   ./scripts/04-start.sh --observability   # + Kibana
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

PROFILE_ARGS=()
[[ "${1:-}" == "--observability" ]] && PROFILE_ARGS=(--profile observability)

log "Validating compose configuration ..."
dc "${PROFILE_ARGS[@]}" config -q

log "Starting the stack (project: ${COMPOSE_PROJECT_NAME}) ..."
dc "${PROFILE_ARGS[@]}" up -d

log "Containers:"
dc "${PROFILE_ARGS[@]}" ps

cat <<EOF

Alfresco is starting. First boot takes several minutes (DB + index init).
  Repository : https://${DOMAIN:-<domain>}/alfresco
  Share      : https://${DOMAIN:-<domain>}/share
  Modern UI  : https://${DOMAIN:-<domain>}/content-app/
  Admin       : https://${DOMAIN:-<domain>}/admin/

Follow logs:  docker compose logs -f alfresco
Status      :  ./scripts/06-status.sh
EOF
