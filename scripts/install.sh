#!/usr/bin/env bash
# Install the cameras dashboard on a Linux host (tested on Raspberry Pi OS).
#
# Usage:
#   On the Pi:   sudo bash scripts/install.sh
#   From a Mac:  sshpass -p "$RPI_PASSWORD" ssh "$RPI_USER@$RPI_HOST" 'sudo bash -s' < scripts/install.sh
#
# Expects to be run from the repo root so it can find config/, www/, and systemd/.

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run as root (sudo)." >&2
  exit 1
fi

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
HOSTNAME_NEW="${RPI_HOSTNAME:-cameras}"

# --- 1. Detect architecture and download go2rtc -------------------------------
detect_asset() {
  local arch
  arch="$(uname -m)"
  case "$arch" in
    x86_64)  echo go2rtc_linux_amd64 ;;
    aarch64|arm64) echo go2rtc_linux_arm64 ;;
    armv7*|armv6*) echo go2rtc_linux_arm ;;  # works for ARMv6+, covers Pi 1/2/3/Zero
    *) echo "Unsupported architecture: $arch" >&2; exit 1 ;;
  esac
}

ASSET="$(detect_asset)"
BIN_URL="https://github.com/AlexxIT/go2rtc/releases/latest/download/${ASSET}"

echo ">> Downloading go2rtc (${ASSET})..."
curl -fsSL -o /usr/local/bin/go2rtc "$BIN_URL"
chmod +x /usr/local/bin/go2rtc
/usr/local/bin/go2rtc --version

# --- 2. User, directories, files ----------------------------------------------
echo ">> Creating go2rtc user and directories..."
id go2rtc >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin go2rtc
mkdir -p /etc/go2rtc /var/lib/go2rtc/www

CONFIG_SRC="${REPO_ROOT}/config/go2rtc.yaml"
CONFIG_EXAMPLE="${REPO_ROOT}/config/go2rtc.yaml.example"
if [[ ! -f "$CONFIG_SRC" ]]; then
  if [[ -f "$CONFIG_EXAMPLE" ]]; then
    echo "!! config/go2rtc.yaml is missing."
    echo "   Copy config/go2rtc.yaml.example to config/go2rtc.yaml, edit your streams, and re-run."
    exit 1
  else
    echo "!! Neither config/go2rtc.yaml nor config/go2rtc.yaml.example was found." >&2
    exit 1
  fi
fi

echo ">> Installing config, dashboard, and systemd unit..."
install -m 0644 "$CONFIG_SRC" /etc/go2rtc/go2rtc.yaml
install -m 0644 "${REPO_ROOT}/www/index.html" /var/lib/go2rtc/www/index.html
install -m 0644 "${REPO_ROOT}/systemd/go2rtc.service" /etc/systemd/system/go2rtc.service
chown -R go2rtc:go2rtc /etc/go2rtc /var/lib/go2rtc

# --- 3. mDNS hostname so the dashboard is reachable at http://${name}.local/ --
echo ">> Setting hostname to ${HOSTNAME_NEW} and ensuring Avahi is running..."
hostnamectl set-hostname "$HOSTNAME_NEW"
if grep -q '^127\.0\.1\.1' /etc/hosts; then
  sed -i "s/^127\.0\.1\.1.*/127.0.1.1\t${HOSTNAME_NEW}/" /etc/hosts
else
  printf '127.0.1.1\t%s\n' "$HOSTNAME_NEW" >> /etc/hosts
fi
if command -v systemctl >/dev/null 2>&1; then
  systemctl enable --now avahi-daemon 2>/dev/null || echo "   (avahi-daemon not installed — install it for mDNS: apt install avahi-daemon)"
fi

# --- 4. Start the service -----------------------------------------------------
echo ">> Enabling and starting go2rtc..."
systemctl daemon-reload
systemctl enable --now go2rtc
sleep 2
systemctl --no-pager --full status go2rtc | head -15 || true

PORT="$(awk '/^api:/{f=1;next} f && /listen:/{gsub(/[":]/, "", $2); print $2; exit}' /etc/go2rtc/go2rtc.yaml)"
PORT="${PORT:-80}"
URL="http://${HOSTNAME_NEW}.local/"
[[ "$PORT" != "80" ]] && URL="http://${HOSTNAME_NEW}.local:${PORT}/"

cat <<EOF

================================================================
Install complete. Open ${URL} on any device on this LAN.

If the dashboard says "No streams configured", edit
  /etc/go2rtc/go2rtc.yaml
and add entries under \`streams:\`, then run:
  sudo systemctl restart go2rtc
================================================================
EOF
