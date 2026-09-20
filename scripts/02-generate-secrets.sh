#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 02 - Generate .env with strong secrets, the PKCS12 metadata keystore and the
#      internal TLS certificate.
#
# Usage:
#   ./scripts/02-generate-secrets.sh <internal-host-or-ip>
# or set DOMAIN in the environment.
#
# The keystore holds the key used to encrypt sensitive metadata. BACK IT UP and
# never lose it: if it changes, previously encrypted metadata cannot be read.
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_cmd openssl
require_cmd iconv

[[ -f .env.example ]] || die ".env.example not found in $ROOT_DIR (hidden file, often skipped by scp/copy). Fetch it from the deployment machine."

KEYSTORE_DIR="${ALFRESCO_KEYSTORE_DIR:-./config/alfresco/keystore}"
KEYTOOL_IMAGE="${KEYTOOL_IMAGE:-eclipse-temurin:17-jre}"

DOMAIN_IN="${1:-${DOMAIN:-}}"

if [[ -z "$DOMAIN_IN" ]]; then read -r -p "Internal host name or IP [alfresco.intra.local]: " DOMAIN_IN; fi
DOMAIN_IN="${DOMAIN_IN:-alfresco.intra.local}"

gen_pw() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c "${1:-28}"; }

# NTLMv1 (MD4 of UTF-16LE) - the encoding expected by
# alfresco_user_store.adminpassword for the initial admin user.
ntlm_hash() {
  printf '%s' "$1" | iconv -t UTF-16LE | openssl dgst -md4 -provider legacy -provider default 2>/dev/null | awk '{print $2}'
}

ALFRESCO_ADMIN_PASSWORD="$(gen_pw 24)"
ALFRESCO_ADMIN_PASSWORD_HASH="$(ntlm_hash "$ALFRESCO_ADMIN_PASSWORD")"
[[ -n "$ALFRESCO_ADMIN_PASSWORD_HASH" ]] || die "Failed to compute the NTLM hash (requires openssl with the legacy provider + iconv)."
POSTGRES_PASSWORD="$(gen_pw 32)"
ACTIVEMQ_ADMIN_PASSWORD="$(gen_pw 32)"
ALFRESCO_SHARED_SECRET="$(gen_pw 40)"
ALFRESCO_KEYSTORE_PASSWORD="$(gen_pw 32)"

if [[ -f .env ]]; then
  warn ".env already exists."
  if ! confirm "Overwrite it? (a backup .env.bak will be kept)"; then
    die "Aborted. Existing .env left untouched."
  fi
  cp .env ".env.bak.$(date +%Y%m%d%H%M%S)"
fi

log "Writing .env ..."
cp .env.example .env
sed -i \
  -e "s|^DOMAIN=.*|DOMAIN=${DOMAIN_IN}|" \
  -e "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=${POSTGRES_PASSWORD}|" \
  -e "s|^ACTIVEMQ_ADMIN_PASSWORD=.*|ACTIVEMQ_ADMIN_PASSWORD=${ACTIVEMQ_ADMIN_PASSWORD}|" \
  -e "s|^ALFRESCO_ADMIN_PASSWORD=.*|ALFRESCO_ADMIN_PASSWORD=${ALFRESCO_ADMIN_PASSWORD}|" \
  -e "s|^ALFRESCO_ADMIN_PASSWORD_HASH=.*|ALFRESCO_ADMIN_PASSWORD_HASH=${ALFRESCO_ADMIN_PASSWORD_HASH}|" \
  -e "s|^ALFRESCO_SHARED_SECRET=.*|ALFRESCO_SHARED_SECRET=${ALFRESCO_SHARED_SECRET}|" \
  -e "s|^ALFRESCO_KEYSTORE_PASSWORD=.*|ALFRESCO_KEYSTORE_PASSWORD=${ALFRESCO_KEYSTORE_PASSWORD}|" \
  .env
chmod 600 .env

# --- Keystore ----------------------------------------------------------------
mkdir -p "$KEYSTORE_DIR" ./config/alfresco/extension
if [[ -s "$KEYSTORE_DIR/keystore" ]]; then
  warn "A keystore already exists at $KEYSTORE_DIR/keystore - keeping it."
  warn "The passwords written to .env may NOT match that keystore. Verify before starting."
else
  require_cmd docker
  log "Generating PKCS12/AES-256 metadata keystore using image $KEYTOOL_IMAGE ..."
  docker run --rm -v "$(cd "$KEYSTORE_DIR" && pwd)":/out "$KEYTOOL_IMAGE" \
    keytool -genseckey -alias metadata -keyalg AES -keysize 256 \
      -storetype PKCS12 -keystore /out/keystore \
      -storepass "$ALFRESCO_KEYSTORE_PASSWORD"
  # The repository container runs as a non-root user (uid 33000): it must be
  # able to read the keystore. Confidentiality is ensured by the password.
  chmod 644 "$KEYSTORE_DIR/keystore"
  log "Keystore created at $KEYSTORE_DIR/keystore (PKCS12, AES-256)"
fi

# --- Internal TLS certificate ------------------------------------------------
if [[ -s ./config/traefik/certs/server.crt ]]; then
  warn "TLS certificate already present at ./config/traefik/certs/server.crt - keeping it."
else
  # Reload .env so HOST_IP (just written) is available.
  set -a; # shellcheck disable=SC1091
  source ./.env; set +a
  CERT_HOSTS=("$DOMAIN_IN")
  [[ -n "${HOST_IP:-}" ]] && CERT_HOSTS+=("$HOST_IP")
  log "Generating self-signed TLS certificate for: ${CERT_HOSTS[*]} ..."
  "$ROOT_DIR/scripts/10-generate-cert.sh" "${CERT_HOSTS[@]}"
fi

trap - EXIT
# Do not print secrets to the console.
cat <<EOF

============================================================
 Deployment secrets generated
============================================================
 Host        : ${DOMAIN_IN}
 Admin login : admin
 Admin pwd   : ${ALFRESCO_ADMIN_PASSWORD}
 .env        : $(pwd)/.env   (chmod 600)
 Keystore    : ${KEYSTORE_DIR}/keystore
 TLS cert    : ./config/traefik/certs/server.crt

 Store these credentials in your password manager NOW.
 The admin password is only applied when the database is empty
 (brand-new deployment).
============================================================
EOF
