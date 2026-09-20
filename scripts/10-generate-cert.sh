#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 10 - Generate a self-signed TLS certificate for the internal host name / IP.
# Traefik uses it as its default certificate (config/traefik/dynamic/tls.yml).
#
#   ./scripts/10-generate-cert.sh [host-or-ip]
#
# To use a corporate/internal CA certificate instead, simply replace:
#   config/traefik/certs/server.crt
#   config/traefik/certs/server.key
# and restart Traefik (docker compose restart traefik).
# -----------------------------------------------------------------------------
set -euo pipefail
# shellcheck disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

require_cmd openssl

HOSTS=("$@")
if [[ ${#HOSTS[@]} -eq 0 ]]; then
  [[ -n "${DOMAIN:-}" ]] && HOSTS+=("$DOMAIN")
  [[ -n "${HOST_IP:-}" ]] && HOSTS+=("$HOST_IP")
fi
[[ ${#HOSTS[@]} -gt 0 ]] || die "Provide at least one host name or IP (or set DOMAIN in .env)."

CERT_DIR="${TLS_CERT_DIR:-./config/traefik/certs}"
DYN_DIR="${TLS_DYN_DIR:-./config/traefik/dynamic}"
mkdir -p "$CERT_DIR" "$DYN_DIR"

if [[ -s "$CERT_DIR/server.crt" ]]; then
  warn "Certificate already exists at $CERT_DIR/server.crt"
  confirm "Overwrite it?" || die "Aborted."
fi

# Subject Alternative Names: IP for addresses, DNS (+ short name) otherwise.
CN="${HOSTS[0]}"
SAN=""
for h in "${HOSTS[@]}"; do
  if [[ "$h" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    SAN="${SAN},IP:${h}"
  else
    SAN="${SAN},DNS:${h}"
    SHORT="${h%%.*}"
    [[ "$SHORT" != "$h" ]] && SAN="${SAN},DNS:${SHORT}"
  fi
done
SAN="${SAN#,}"

cat > "$CERT_DIR/openssl.cnf" <<EOF
[req]
default_bits = 4096
prompt = no
default_md = sha256
distinguished_name = dn
x509_extensions = v3_req

[dn]
C = FR
O = Alfresco
CN = ${CN}

[v3_req]
subjectAltName = ${SAN}
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
basicConstraints = critical, CA:false
EOF

log "Generating 4096-bit self-signed certificate for '${CN}' (SAN: ${SAN}) ..."
openssl req -x509 -nodes -newkey rsa:4096 -days 3650 \
  -keyout "$CERT_DIR/server.key" \
  -out "$CERT_DIR/server.crt" \
  -config "$CERT_DIR/openssl.cnf" >/dev/null 2>&1
chmod 600 "$CERT_DIR/server.key"
chmod 644 "$CERT_DIR/server.crt"
rm -f "$CERT_DIR/openssl.cnf"

cat > "$DYN_DIR/tls.yml" <<'YML'
# Default TLS certificate used by Traefik for every router.
tls:
  certificates:
    - certFile: /etc/traefik/certs/server.crt
      keyFile: /etc/traefik/certs/server.key
  stores:
    default:
      defaultCertificate:
        certFile: /etc/traefik/certs/server.crt
        keyFile: /etc/traefik/certs/server.key
YML

log "Certificate : $CERT_DIR/server.crt"
log "Private key : $CERT_DIR/server.key"
log "Traefik conf: $DYN_DIR/tls.yml"
log "Fingerprint :"
openssl x509 -in "$CERT_DIR/server.crt" -noout -fingerprint -sha256 | sed 's/^/  /'
log "Import this certificate on the back-office hosts to avoid TLS warnings."
