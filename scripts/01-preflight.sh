#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 01 - Preflight checks before starting the Alfresco stack.
# Verifies tooling, host resources, kernel settings, DNS and ports.
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

ERRORS=0
ok()   { printf '\033[1;32m[ OK ]\033[0m %s\n' "$*"; }
bad()  { printf '\033[1;31m[FAIL]\033[0m %s\n' "$*"; ERRORS=$((ERRORS + 1)); }
note() { printf '\033[1;33m[INFO]\033[0m %s\n' "$*"; }

log "Preflight checks"

# --- Tooling -----------------------------------------------------------------
if command -v docker >/dev/null 2>&1; then ok "docker: $(docker --version)"; else bad "docker is not installed"; fi
if docker compose version >/dev/null 2>&1; then ok "compose: $(docker compose version --short 2>/dev/null || echo ok)"; else bad "'docker compose' plugin is missing"; fi
if command -v curl >/dev/null 2>&1; then ok "curl present"; else bad "curl is not installed"; fi

# --- .env --------------------------------------------------------------------
if [[ -f .env ]]; then
  ok ".env present"
  for v in DOMAIN POSTGRES_PASSWORD ACTIVEMQ_ADMIN_PASSWORD ALFRESCO_ADMIN_PASSWORD ALFRESCO_ADMIN_PASSWORD_HASH ALFRESCO_SHARED_SECRET ALFRESCO_KEYSTORE_PASSWORD; do
    val="${!v:-}"
    if [[ -z "$val" ]]; then bad "$v is not set in .env"
    elif [[ "$val" == CHANGE_ME* ]]; then bad "$v still holds a placeholder value"
    else ok "$v is set"; fi
  done
  [[ "${DOMAIN:-}" == "alfresco.intra.local" ]] && note "DOMAIN is still the default example value (alfresco.intra.local)"
else
  bad ".env not found (copy .env.example and run scripts/02-generate-secrets.sh)"
fi

# --- Compose validation ------------------------------------------------------
if docker compose version >/dev/null 2>&1 && [[ -f .env ]]; then
  if dc config -q >/dev/null 2>&1; then ok "docker-compose.yml is valid"; else bad "docker-compose.yml is invalid (run: docker compose config)"; fi
fi

# --- Metadata keystore -------------------------------------------------------
KEYSTORE_DIR="${ALFRESCO_KEYSTORE_DIR:-./config/alfresco/keystore}"
if [[ -s "$KEYSTORE_DIR/keystore" ]]; then ok "metadata keystore present"; else bad "metadata keystore missing: $KEYSTORE_DIR/keystore (run scripts/02-generate-secrets.sh)"; fi

# --- Internal TLS certificate ------------------------------------------------
if [[ -s ./config/traefik/certs/server.crt ]]; then ok "TLS certificate present"; else bad "TLS certificate missing: ./config/traefik/certs/server.crt (run scripts/10-generate-cert.sh)"; fi

# --- RAM ---------------------------------------------------------------------
if [[ -r /proc/meminfo ]]; then
  total_mb=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1024 ))
  swap_mb=$(( $(awk '/SwapTotal/{print $2}' /proc/meminfo) / 1024 ))
  if [[ $total_mb -ge 15000 ]]; then ok "RAM: ${total_mb} MiB"
  elif [[ $total_mb -ge 7000 ]]; then note "RAM: ${total_mb} MiB - minimum, performance will be tight (16 GiB recommended)"
  else bad "RAM: ${total_mb} MiB - at least 8 GiB required (16 GiB recommended)"; fi
  if [[ $swap_mb -ge 2048 ]]; then ok "Swap: ${swap_mb} MiB"; else note "Swap: ${swap_mb} MiB - 2 GiB+ recommended"; fi
fi

# --- Disk --------------------------------------------------------------------
avail_gb=$(df -Pk /var/lib/docker 2>/dev/null | awk 'NR==2{print int($4/1024/1024)}' || echo 0)
if [[ ${avail_gb:-0} -ge 50 ]]; then ok "Free disk on /var/lib/docker: ${avail_gb} GiB"
elif [[ ${avail_gb:-0} -ge 20 ]]; then note "Free disk: ${avail_gb} GiB - content store will grow, 50 GiB+ recommended"
else bad "Free disk: ${avail_gb} GiB - at least 20 GiB required"; fi

# --- Kernel (Elasticsearch) --------------------------------------------------
if [[ -r /proc/sys/vm/max_map_count ]]; then
  mmc=$(cat /proc/sys/vm/max_map_count)
  if [[ $mmc -ge 262144 ]]; then ok "vm.max_map_count=$mmc"; else bad "vm.max_map_count=$mmc (< 262144). Add to /etc/sysctl.d and run sysctl -p"; fi
fi

# --- CPU ---------------------------------------------------------------------
ncpu=$(nproc 2>/dev/null || echo 0)
if [[ $ncpu -ge 4 ]]; then ok "CPU cores: $ncpu"; else bad "CPU cores: $ncpu - 4 vCPU recommended"; fi

# --- Internal host name (LAN) ------------------------------------------------
if [[ -n "${DOMAIN:-}" ]]; then
  if [[ "$DOMAIN" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    ok "DOMAIN is a LAN IP: $DOMAIN"
  elif getent hosts "$DOMAIN" >/dev/null 2>&1; then
    ok "$DOMAIN resolves to: $(getent hosts "$DOMAIN" | awk '{print $1}' | tr '\n' ' ')"
  else
    note "$DOMAIN does not resolve from this host - fine if clients use the IP; add a DNS/hosts entry for name-based access"
  fi
fi

# --- Ports -------------------------------------------------------------------
for port in 80 443; do
  if command -v ss >/dev/null 2>&1 && ss -ltn 2>/dev/null | awk '{print $4}' | grep -q ":$port$"; then
    bad "TCP port $port is already in use on this host"
  else ok "TCP port $port is free"; fi
done

echo
if [[ $ERRORS -gt 0 ]]; then die "$ERRORS check(s) failed. Fix the issues above before starting."; else log "All checks passed."; fi
