#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${SCRIPT_DIR}/lib.sh"

load_deploy_config

PRIVATE_KEY_PATH="${CLIENT_SECRET_DIR}/client_private.key"
PUBLIC_KEY_PATH="${CLIENT_SECRET_DIR}/client_public.key"
HELPER_IMAGE="${DOCKER_IMAGE_NAME}:${DOCKER_IMAGE_TAG}"

mkdir -p "${CLIENT_SECRET_DIR}"

if [[ -f "${PRIVATE_KEY_PATH}" || -f "${PUBLIC_KEY_PATH}" ]] && [[ "${FORCE:-0}" != "1" ]]; then
  die "Client key pair already exists at ${CLIENT_SECRET_DIR}. Re-run with FORCE=1 to overwrite."
fi

umask 077

if command -v wg >/dev/null 2>&1; then
  wg genkey > "${PRIVATE_KEY_PATH}"
  wg pubkey < "${PRIVATE_KEY_PATH}" > "${PUBLIC_KEY_PATH}"
elif command -v docker >/dev/null 2>&1; then
  docker build -t "${HELPER_IMAGE}" "${REPO_ROOT}/docker/wireguard-go" >/dev/null
  docker run --rm --entrypoint sh "${HELPER_IMAGE}" -c 'wg genkey' > "${PRIVATE_KEY_PATH}"
  docker run --rm -i --entrypoint sh "${HELPER_IMAGE}" -c 'wg pubkey' < "${PRIVATE_KEY_PATH}" > "${PUBLIC_KEY_PATH}"
else
  die "Neither wg nor docker is available locally for client key generation."
fi

chmod 0600 "${PRIVATE_KEY_PATH}" "${PUBLIC_KEY_PATH}"

printf 'Client private key: %s\n' "${PRIVATE_KEY_PATH}"
printf 'Client public key: %s\n' "${PUBLIC_KEY_PATH}"
