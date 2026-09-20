#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 06 - Status: containers, health, endpoints, volume usage.
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

log "Containers"
dc ps

echo
log "Unhealthy containers (if any)"
unhealthy=$(docker ps --filter "label=com.docker.compose.project=${COMPOSE_PROJECT_NAME}" \
  --filter "health=unhealthy" --format '{{.Names}}' || true)
[[ -n "$unhealthy" ]] && echo "$unhealthy" || echo "none"

echo
log "Endpoints"
for path in /alfresco /share /content-app/ /admin/; do
  code=$(curl -k -s -o /dev/null -w '%{http_code}' --max-time 10 "https://${DOMAIN}${path}" || echo "---")
  printf '  https://%s%-14s -> %s\n' "${DOMAIN}" "${path}" "${code}"
done

echo
log "Volume usage"
docker system df -v 2>/dev/null | awk -v p="${COMPOSE_PROJECT_NAME}" '
  NR==1 {next}
  $1 ~ "^"p"_" {printf "  %-28s %s\n", $1, $3}
' || true

echo
log "Recent repository errors"
dc logs --since 10m alfresco 2>/dev/null | grep -iE '\bERROR\b|\bFATAL\b' | tail -n 15 || echo "none"
