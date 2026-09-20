#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 03 - Pull all pinned images.
#   ./scripts/03-pull-images.sh                 # pull on this host
#   ./scripts/03-pull-images.sh --save bundle.tar   # pull then export a tarball
#
# The tarball can be copied to an air-gapped server and loaded with:
#   docker load -i bundle.tar
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_cmd docker
[[ -f .env ]] || die ".env not found (run scripts/02-generate-secrets.sh first)."

SAVE_FILE=""
if [[ "${1:-}" == "--save" ]]; then SAVE_FILE="${2:-alfresco-images.tar}"; fi

mapfile -t RAW < <(grep -vE '^\s*(#|$)' scripts/images.txt)

IMAGES=()
log "Resolving image references from .env ..."
for line in "${RAW[@]}"; do
  IMAGES+=("$(eval echo "$line")")
done

log "Pulling ${#IMAGES[@]} images ..."
for img in "${IMAGES[@]}"; do
  log "  -> $img"
  docker pull "$img"
done

if [[ -n "$SAVE_FILE" ]]; then
  log "Exporting images to $SAVE_FILE (this can take a while) ..."
  docker save -o "$SAVE_FILE" "${IMAGES[@]}"
  log "Bundle written: $SAVE_FILE  ($(du -h "$SAVE_FILE" | cut -f1))"
fi

log "All images available."
