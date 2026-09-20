#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# 00 - Install Docker Engine + Compose plugin (Debian/Ubuntu and RHEL families)
# Run as root (or via sudo) on the production server.
# -----------------------------------------------------------------------------
set -euo pipefail

log() { printf '\033[1;34m[*]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

[[ "$(id -u)" -eq 0 ]] || die "Run as root: sudo $0"

if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  log "Docker and the compose plugin are already installed."
  docker --version
  docker compose version
  exit 0
fi

log "Installing Docker Engine using the official convenience script..."
curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
sh /tmp/get-docker.sh
rm -f /tmp/get-docker.sh

log "Enabling and starting the Docker service..."
systemctl enable --now docker

log "Applying container host prerequisites..."
# Elasticsearch requires vm.max_map_count >= 262144
cat >/etc/sysctl.d/99-alfresco.conf <<'EOF'
vm.max_map_count = 262144
vm.swappiness = 1
fs.file-max = 200000
EOF
sysctl --system >/dev/null

# Raise file descriptors for the Docker daemon
mkdir -p /etc/systemd/system/docker.service.d
cat >/etc/systemd/system/docker.service.d/limits.conf <<'EOF'
[Service]
LimitNOFILE=65536
EOF
systemctl daemon-reload
systemctl restart docker

# Log rotation for containers (global default)
cat >/etc/docker/daemon.json <<'EOF'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "5" },
  "live-restore": true
}
EOF
systemctl restart docker

log "Done."
docker --version
docker compose version
log "If you want to run docker as a non-root user: usermod -aG docker <user>"
