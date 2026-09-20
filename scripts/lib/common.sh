#!/usr/bin/env bash
# Shared helpers for the Alfresco production deployment scripts.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT_DIR"

if [[ -f .env ]]; then
  set -a
  # shellcheck disable=SC1091
  source ./.env
  set +a
fi

export COMPOSE_PROJECT_NAME="${COMPOSE_PROJECT_NAME:-alfresco}"

log()  { printf '\033[1;34m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Required command not found: $1"
}

dc() {
  docker compose version >/dev/null 2>&1 || die "'docker compose' (v2 plugin) is required."
  docker compose "$@"
}

require_env() {
  local name
  for name in "$@"; do
    [[ -n "${!name:-}" ]] || die "Missing variable in .env: $name"
  done
}

# Fail if a value is still the shipped placeholder.
require_secret() {
  local name="$1" val="${!1:-}"
  [[ -n "$val" ]] || die "Missing variable in .env: $name"
  case "$val" in
    CHANGE_ME*|*example.com|changeit|secret) die "$name still holds a placeholder value in .env." ;;
  esac
}

confirm() {
  local answer
  read -r -p "$1 [y/N] " answer
  [[ "$answer" =~ ^[Yy]$ ]]
}
