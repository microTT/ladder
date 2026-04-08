#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${SCRIPT_DIR}/lib.sh"

require_cmd ssh
load_deploy_config
ensure_safe_remote_app_dir

ENV_PREFIX="$(remote_env_assignments REMOTE_APP_DIR "${REMOTE_APP_DIR}" WG_LISTEN_PORT "${WG_LISTEN_PORT}")"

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

printf '== compose ps ==\n'
compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" ps || true

printf '\n== recent logs ==\n'
compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" logs --tail=50 wireguard || true

printf '\n== UDP listener ==\n'
ss -lunp | awk -v p=":${WG_LISTEN_PORT}" '$5 ~ p {print $0}' || true

printf '\n== wg show ==\n'
compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" exec -T wireguard wg show || true
REMOTE
