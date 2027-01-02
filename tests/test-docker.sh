#!/usr/bin/env bash
# Run only the Docker step of install.sh. It installs packages, so use it on throwaway machines.
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if command -v docker >/dev/null; then
  echo "Docker is already installed, so there is nothing to test" >&2; exit 1
fi

# Used by the functions
# shellcheck disable=SC2034
ROOT=1 FAILED=""
for name in log warn die failed disk_works check_disk has run_root find_brew install_docker; do
  eval "$(awk -v start="$name() {" 'index($0, start) == 1 { found = 1 } found { print } found && /}$/ && (/^}/ || index($0, start) == 1) { exit }' "$repo/install.sh")"
done
install_docker
test -z "$FAILED"
docker --version
docker compose version
docker buildx version
# A second run changes nothing
test -z "$(install_docker)"
echo "ok: docker"
