#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

log() {
  printf '[%s] %s\n' "${0##*/}" "$*" >&2
}

die() {
  log "ERROR: $*"
  exit 1
}

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Missing required command: $1"
}

abs_path() {
  python3 - "$1" <<'PY'
import os
import sys

print(os.path.abspath(sys.argv[1]))
PY
}

source_env_file() {
  local env_file="$1"

  [[ -f "${env_file}" ]] || die "Missing env file: ${env_file}"

  set -a
  # shellcheck disable=SC1090
  source "${env_file}"
  set +a
}

load_deploy_config() {
  local env_file="${DEPLOY_ENV_FILE:-${REPO_ROOT}/config/deploy.env}"

  [[ -f "${env_file}" ]] || die "Missing config/deploy.env. Copy config/deploy.env.example first."
  source_env_file "${env_file}"

  if [[ -f "${REPO_ROOT}/config/client.env" ]]; then
    source_env_file "${REPO_ROOT}/config/client.env"
  fi

  : "${SSH_HOST:?Missing SSH_HOST}"
  : "${SSH_PORT:?Missing SSH_PORT}"
  : "${SSH_USER:?Missing SSH_USER}"
  : "${SSH_KEY_PATH:?Missing SSH_KEY_PATH}"
  : "${REMOTE_APP_DIR:?Missing REMOTE_APP_DIR}"
  : "${WG_LISTEN_PORT:?Missing WG_LISTEN_PORT}"
  : "${WG_TUNNEL_CIDR:?Missing WG_TUNNEL_CIDR}"
  : "${WG_SERVER_IP:?Missing WG_SERVER_IP}"
  : "${WG_CLIENT_IP:?Missing WG_CLIENT_IP}"
  : "${WG_CLIENT_ALLOWED_IPS:?Missing WG_CLIENT_ALLOWED_IPS}"
  : "${WG_PERSISTENT_KEEPALIVE:?Missing WG_PERSISTENT_KEEPALIVE}"
  : "${CLIENT_NAME:?Missing CLIENT_NAME}"
  : "${DOCKER_IMAGE_NAME:?Missing DOCKER_IMAGE_NAME}"
  : "${DOCKER_IMAGE_TAG:?Missing DOCKER_IMAGE_TAG}"

  SSH_KEY_ABS="$(abs_path "${SSH_KEY_PATH}")"
  [[ -f "${SSH_KEY_ABS}" ]] || die "Missing SSH private key: ${SSH_KEY_ABS}"

  OUT_DIR="${REPO_ROOT}/out"
  CLIENT_SECRET_DIR="${REPO_ROOT}/.secrets/client/${CLIENT_NAME}"
  mkdir -p "${OUT_DIR}"

  export SCRIPT_DIR REPO_ROOT SSH_KEY_ABS OUT_DIR CLIENT_SECRET_DIR
}

ensure_safe_remote_app_dir() {
  [[ "${REMOTE_APP_DIR}" == /* ]] || die "REMOTE_APP_DIR must be an absolute path"

  case "${REMOTE_APP_DIR}" in
    /|/opt|/root|/home|/usr|/var|/etc|/tmp)
      die "REMOTE_APP_DIR must point to a dedicated project directory, not a broad system path"
      ;;
  esac

  [[ "${REMOTE_APP_DIR}" == */*/* ]] || die "REMOTE_APP_DIR must include a dedicated leaf directory"
}

remote_target() {
  printf '%s@%s' "${SSH_USER}" "${SSH_HOST}"
}

setup_ssh_transport() {
  SSH_ARGS=(
    -i "${SSH_KEY_ABS}"
    -p "${SSH_PORT}"
    -o BatchMode=yes
    -o StrictHostKeyChecking=accept-new
    -o ServerAliveInterval=15
    -o ServerAliveCountMax=3
  )
  SCP_ARGS=(
    -i "${SSH_KEY_ABS}"
    -P "${SSH_PORT}"
    -o BatchMode=yes
    -o StrictHostKeyChecking=accept-new
  )
}

ssh_cmd() {
  setup_ssh_transport
  ssh "${SSH_ARGS[@]}" "$(remote_target)" "$@"
}

scp_to_remote() {
  local src="$1"
  local dest="$2"

  setup_ssh_transport
  scp "${SCP_ARGS[@]}" -r "${src}" "$(remote_target):${dest}"
}

shell_quote() {
  printf "%s" "$1" | sed "s/'/'\\\\''/g"
}

remote_env_assignments() {
  local key value

  while (($#)); do
    key="$1"
    value="$2"
    shift 2
    printf "%s='%s' " "${key}" "$(shell_quote "${value}")"
  done
}
