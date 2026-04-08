#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${SCRIPT_DIR}/lib.sh"

require_cmd ssh
require_cmd scp
load_deploy_config
ensure_safe_remote_app_dir

BOOTSTRAP_LOCAL="${REPO_ROOT}/remote/install/bootstrap.sh"
BOOTSTRAP_REMOTE_DIR="${REMOTE_APP_DIR}/.install"
BOOTSTRAP_REMOTE_PATH="${BOOTSTRAP_REMOTE_DIR}/bootstrap.sh"
ENV_PREFIX="$(remote_env_assignments REMOTE_APP_DIR "${REMOTE_APP_DIR}" SSH_USER "${SSH_USER}")"

ssh_cmd "${ENV_PREFIX}bash -seuo pipefail" <<'REMOTE'
sudo -n install -d -m 0755 -o "${USER}" -g "$(id -gn)" "${REMOTE_APP_DIR}/.install"
REMOTE

scp_to_remote "${BOOTSTRAP_LOCAL}" "${BOOTSTRAP_REMOTE_PATH}"

ssh_cmd "${ENV_PREFIX}bash -seuo pipefail" <<'REMOTE'
sudo -n bash "${REMOTE_APP_DIR}/.install/bootstrap.sh" "${REMOTE_APP_DIR}" "${SSH_USER}"
sudo -n rm -rf "${REMOTE_APP_DIR}/.install"
REMOTE

printf 'Docker bootstrap completed for %s\n' "${SSH_HOST}"
