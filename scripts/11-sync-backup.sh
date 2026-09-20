#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 11 - Copy the local backups to an external destination (rsync over SSH).
#
# The destination is read from BACKUP_REMOTE in .env, e.g.:
#   BACKUP_REMOTE=backup@nas.intra:/volume1/backups/alfresco
#
# Passwordless SSH key auth must be set up for the root account:
#   ssh-keygen -t ed25519 -N "" -f /root/.ssh/id_ed25519
#   ssh-copy-id -p <port> backup@nas.intra
#
# If BACKUP_REMOTE is empty, the script exits without error (nothing to do).
# The local retention (07-backup.sh) prunes old backups; this sync is additive,
# so the external side keeps a longer history. Manage it on the destination.
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

BACKUP_DIR="${BACKUP_DIR:-./backups}"
REMOTE="${BACKUP_REMOTE:-}"
MOUNT_CHECK="${BACKUP_REMOTE_MOUNT:-}"

if [[ -z "$REMOTE" ]]; then
  warn "BACKUP_REMOTE is not set in .env - external copy skipped."
  exit 0
fi

# Safety: if the destination is a mounted filesystem, refuse to write when it is
# not actually mounted (otherwise the copy would silently land on the local disk).
if [[ -n "$MOUNT_CHECK" ]] && ! mountpoint -q "$MOUNT_CHECK"; then
  die "External destination '$MOUNT_CHECK' is not mounted - aborting to avoid writing to the local disk."
fi

require_cmd rsync

[[ -d "$BACKUP_DIR" ]] || die "No backup directory: $BACKUP_DIR"

# For a local path, make sure the target directory exists.
case "$REMOTE" in
  /*) mkdir -p "$REMOTE" ;;
esac

log "Syncing $BACKUP_DIR -> $REMOTE ..."
rsync -az --info=stats1 "$BACKUP_DIR"/ "$REMOTE"/
log "External copy done: $REMOTE"
