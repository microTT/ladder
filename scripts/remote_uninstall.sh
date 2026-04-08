#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${SCRIPT_DIR}/lib.sh"

require_cmd ssh
load_deploy_config
ensure_safe_remote_app_dir

ENV_PREFIX="$(remote_env_assignments REMOTE_APP_DIR "${REMOTE_APP_DIR}")"

ssh_cmd "${ENV_PREFIX}bash -seuo pipefail" <<'REMOTE'
compose_cmd() {
  if sudo -n docker compose version >/dev/null 2>&1; then
    sudo -n docker compose "$@"
  elif command -v docker-compose >/dev/null 2>&1 && docker-compose version >/dev/null 2>&1; then
    docker-compose "$@"
  elif command -v docker-compose >/dev/null 2>&1 && sudo -n docker-compose version >/dev/null 2>&1; then
    sudo -n docker-compose "$@"
  else
    return 0
  fi
}

if sudo -n test -f "${REMOTE_APP_DIR}/compose.yaml"; then
  compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" down --remove-orphans --volumes || true
fi

sudo -n rm -rf "${REMOTE_APP_DIR}"
REMOTE

printf 'Remote uninstall completed for %s\n' "${SSH_HOST}"
