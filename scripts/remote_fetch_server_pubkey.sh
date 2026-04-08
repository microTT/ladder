#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${SCRIPT_DIR}/lib.sh"

require_cmd ssh
load_deploy_config
ensure_safe_remote_app_dir

SERVER_PUBKEY_PATH="${OUT_DIR}/server_public.key"
SERVER_INFO_PATH="${OUT_DIR}/server-info.txt"
ENV_PREFIX="$(remote_env_assignments REMOTE_APP_DIR "${REMOTE_APP_DIR}")"

SERVER_PUBLIC_KEY="$(
  ssh_cmd "${ENV_PREFIX}bash -seuo pipefail" <<'REMOTE'
sudo -n cat "${REMOTE_APP_DIR}/config/server_public.key"
REMOTE
)"

printf '%s\n' "${SERVER_PUBLIC_KEY}" > "${SERVER_PUBKEY_PATH}"
cat > "${SERVER_INFO_PATH}" <<EOF
SSH_HOST=${SSH_HOST}
SSH_PORT=${SSH_PORT}
REMOTE_APP_DIR=${REMOTE_APP_DIR}
WG_ENDPOINT=${SSH_HOST}:${WG_LISTEN_PORT}
SERVER_PUBLIC_KEY_FILE=${SERVER_PUBKEY_PATH}
CLIENT_NAME=${CLIENT_NAME}
EOF

printf 'Server public key: %s\n' "${SERVER_PUBKEY_PATH}"
printf 'Server info: %s\n' "${SERVER_INFO_PATH}"
