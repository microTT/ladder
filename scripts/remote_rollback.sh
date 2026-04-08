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
    echo "Docker Compose is unavailable" >&2
    return 1
  fi
}

rollback_dir="${REMOTE_APP_DIR}/state/rollback"

if sudo -n test -f "${REMOTE_APP_DIR}/compose.yaml"; then
  compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" down --remove-orphans || true
fi

if sudo -n test -f "${rollback_dir}/compose.yaml"; then
  sudo -n cp "${rollback_dir}/compose.yaml" "${REMOTE_APP_DIR}/compose.yaml"
fi

if sudo -n test -f "${rollback_dir}/.env"; then
  sudo -n cp "${rollback_dir}/.env" "${REMOTE_APP_DIR}/.env"
fi

if sudo -n test -f "${rollback_dir}/wg0.conf"; then
  sudo -n cp "${rollback_dir}/wg0.conf" "${REMOTE_APP_DIR}/config/wg0.conf"
fi

if sudo -n test -d "${rollback_dir}/docker/wireguard-go"; then
  sudo -n rm -rf "${REMOTE_APP_DIR}/docker/wireguard-go"
  sudo -n cp -R "${rollback_dir}/docker/wireguard-go" "${REMOTE_APP_DIR}/docker/wireguard-go"
fi

sudo -n rm -rf "${REMOTE_APP_DIR}/.staging"

if sudo -n test -f "${REMOTE_APP_DIR}/compose.yaml"; then
  compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" up -d --remove-orphans || true
fi
REMOTE

printf 'Rollback completed for %s\n' "${SSH_HOST}"
