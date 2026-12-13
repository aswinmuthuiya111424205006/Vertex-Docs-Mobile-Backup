#!/usr/bin/env bash
# JM Vertex Docs — Separate Linux Worker Setup (NO DOCKER)
# Intended to be run ONLY on the dedicated Linux conversion worker VM/VPS
# (NOT inside the Render Free backend container).

set -euo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root (sudo) on the target Debian/Ubuntu worker host."
  exit 1
fi

apt-get update
apt-get install -y --no-install-recommends \
  libreoffice-writer \
  libreoffice-calc \
  libreoffice-impress \
  fonts-liberation \
  fonts-crosextra-carlito \
  fonts-crosextra-caladea \
  fonts-noto-core \
  fonts-dejavu-core \
  ca-certificates \
  curl

# Create unprivileged service account with no login shell
if ! id -u vertex-lo >/dev/null 2>&1; then
  useradd --system --no-create-home --shell /usr/sbin/nologin vertex-lo
fi

mkdir -p /opt/vertex-office-converter
chown -R vertex-lo:vertex-lo /opt/vertex-office-converter

echo "Installed LibreOffice binary: $(command -v soffice || true)"
echo "Next steps:"
echo "  1. Copy built office-converter/dist and package.json to /opt/vertex-office-converter"
echo "  2. Create /etc/vertex-office-converter.env with INTERNAL_SERVICE_SECRET (>= 32 chars)"
echo "  3. Copy systemd/vertex-office-converter.service to /etc/systemd/system/"
echo "  4. systemctl daemon-reload && systemctl enable --now vertex-office-converter"
