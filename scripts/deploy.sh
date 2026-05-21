#!/usr/bin/env bash
# Push local changes to www/index.html and config/go2rtc.yaml to an installed Pi.
# Reads RPI_HOST / RPI_USER / RPI_PASSWORD from .env.
#
# Usage:  bash scripts/deploy.sh [--restart]

set -euo pipefail

REPO_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

if [[ -f .env ]]; then
  # shellcheck disable=SC1091
  set -a; source .env; set +a
fi

: "${RPI_HOST:?RPI_HOST not set (define in .env or environment)}"
: "${RPI_USER:?RPI_USER not set}"
: "${RPI_PASSWORD:?RPI_PASSWORD not set}"

if ! command -v sshpass >/dev/null 2>&1; then
  echo "sshpass is required. macOS:  brew install hudochenkov/sshpass/sshpass" >&2
  exit 1
fi

run_remote() {
  SSHPASS="$RPI_PASSWORD" sshpass -e ssh -o StrictHostKeyChecking=accept-new \
    "$RPI_USER@$RPI_HOST" "$@"
}

push_file() {
  local local_path="$1" remote_path="$2"
  echo ">> $local_path -> $remote_path"
  SSHPASS="$RPI_PASSWORD" sshpass -e ssh -o StrictHostKeyChecking=accept-new \
    "$RPI_USER@$RPI_HOST" "sudo tee '$remote_path' > /dev/null" < "$local_path"
}

push_file "www/index.html" /var/lib/go2rtc/www/index.html
[[ -f config/go2rtc.yaml ]] && push_file "config/go2rtc.yaml" /etc/go2rtc/go2rtc.yaml

if [[ "${1:-}" == "--restart" ]]; then
  echo ">> Restarting go2rtc..."
  run_remote "sudo systemctl restart go2rtc"
fi

echo "Done."
