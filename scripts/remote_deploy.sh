#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${SCRIPT_DIR}/lib.sh"

require_cmd ssh
require_cmd scp
require_cmd python3
load_deploy_config
ensure_safe_remote_app_dir

DEPLOY_ENV_PATH="${DEPLOY_ENV_FILE:-${REPO_ROOT}/config/deploy.env}"
CLIENT_ENV_PATH="${CLIENT_ENV_FILE:-${REPO_ROOT}/config/client.env}"

CLIENT_PUBLIC_KEY_PATH="${CLIENT_SECRET_DIR}/client_public.key"
[[ -f "${CLIENT_PUBLIC_KEY_PATH}" ]] || die "Missing ${CLIENT_PUBLIC_KEY_PATH}. Run scripts/local_generate_client_keys.sh first."

"${SCRIPT_DIR}/remote_preflight.sh" >/dev/null

if ! grep -q '^DEPLOY_ALLOWED=yes$' "${OUT_DIR}/remote-preflight-report.txt"; then
  die "Preflight did not allow deployment. Review ${OUT_DIR}/remote-preflight-report.txt first."
fi

CLIENT_PUBLIC_KEY="$(tr -d '\n' < "${CLIENT_PUBLIC_KEY_PATH}")"
BUNDLE_DIR="$(mktemp -d "${OUT_DIR}/deploy-bundle.XXXXXX")"
STAGING_DIR="${REMOTE_APP_DIR}/.staging/current"

mkdir -p "${BUNDLE_DIR}/config" "${BUNDLE_DIR}/docker"

render_args=(--env-file "${DEPLOY_ENV_PATH}")
if [[ -f "${CLIENT_ENV_PATH}" ]]; then
  render_args+=(--env-file "${CLIENT_ENV_PATH}")
fi

python3 "${SCRIPT_DIR}/render_template.py" \
  "${render_args[@]}" \
  --template "${REPO_ROOT}/remote/compose.yaml.tmpl" \
  --output "${BUNDLE_DIR}/compose.yaml"

python3 "${SCRIPT_DIR}/render_template.py" \
  "${render_args[@]}" \
  --template "${REPO_ROOT}/remote/env.tmpl" \
  --output "${BUNDLE_DIR}/.env"

python3 "${SCRIPT_DIR}/render_template.py" \
  "${render_args[@]}" \
  --set "CLIENT_PUBLIC_KEY=${CLIENT_PUBLIC_KEY}" \
  --template "${REPO_ROOT}/remote/wg0.conf.tmpl" \
  --output "${BUNDLE_DIR}/config/wg0.conf"

cp -R "${REPO_ROOT}/docker/wireguard-go" "${BUNDLE_DIR}/docker/wireguard-go"

ENV_PREFIX="$(remote_env_assignments \
  REMOTE_APP_DIR "${REMOTE_APP_DIR}" \
  DOCKER_IMAGE_NAME "${DOCKER_IMAGE_NAME}" \
  DOCKER_IMAGE_TAG "${DOCKER_IMAGE_TAG}")"

ssh_cmd "${ENV_PREFIX}bash -seuo pipefail" <<'REMOTE'
sudo -n install -d -m 0755 \
  -o "${USER}" -g "$(id -gn)" \
  "${REMOTE_APP_DIR}/.staging/current"
sudo -n install -d -m 0755 \
  "${REMOTE_APP_DIR}" \
  "${REMOTE_APP_DIR}/config" \
  "${REMOTE_APP_DIR}/state" \
  "${REMOTE_APP_DIR}/logs" \
  "${REMOTE_APP_DIR}/state/rollback"
REMOTE

scp_to_remote "${BUNDLE_DIR}/." "${STAGING_DIR}/"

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

docker_cmd() {
  if sudo -n docker version >/dev/null 2>&1; then
    sudo -n docker "$@"
  else
    docker "$@"
  fi
}

rollback_dir="${REMOTE_APP_DIR}/state/rollback"

sudo -n rm -rf "${rollback_dir}/docker"
sudo -n install -d -m 0755 "${rollback_dir}/docker"

if sudo -n test -f "${REMOTE_APP_DIR}/compose.yaml"; then
  sudo -n cp "${REMOTE_APP_DIR}/compose.yaml" "${rollback_dir}/compose.yaml"
fi

if sudo -n test -f "${REMOTE_APP_DIR}/.env"; then
  sudo -n cp "${REMOTE_APP_DIR}/.env" "${rollback_dir}/.env"
fi

if sudo -n test -f "${REMOTE_APP_DIR}/config/wg0.conf"; then
  sudo -n cp "${REMOTE_APP_DIR}/config/wg0.conf" "${rollback_dir}/wg0.conf"
fi

if sudo -n test -d "${REMOTE_APP_DIR}/docker/wireguard-go"; then
  sudo -n cp -R "${REMOTE_APP_DIR}/docker/wireguard-go" "${rollback_dir}/docker/wireguard-go"
fi

sudo -n cp "${REMOTE_APP_DIR}/.staging/current/compose.yaml" "${REMOTE_APP_DIR}/compose.yaml"
sudo -n cp "${REMOTE_APP_DIR}/.staging/current/.env" "${REMOTE_APP_DIR}/.env"
sudo -n cp "${REMOTE_APP_DIR}/.staging/current/config/wg0.conf" "${REMOTE_APP_DIR}/config/wg0.conf"
sudo -n rm -rf "${REMOTE_APP_DIR}/docker/wireguard-go"
sudo -n install -d -m 0755 "${REMOTE_APP_DIR}/docker"
sudo -n cp -R "${REMOTE_APP_DIR}/.staging/current/docker/wireguard-go" "${REMOTE_APP_DIR}/docker/wireguard-go"
sudo -n rm -rf "${REMOTE_APP_DIR}/.staging"

compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" pull || true
docker_cmd build -t "${DOCKER_IMAGE_NAME}:${DOCKER_IMAGE_TAG}" "${REMOTE_APP_DIR}/docker/wireguard-go"
compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" up -d --remove-orphans
compose_cmd -f "${REMOTE_APP_DIR}/compose.yaml" ps
REMOTE

printf 'Remote deployment completed for %s\n' "${SSH_HOST}"
