#!/usr/bin/env bash
set -euo pipefail

REMOTE_APP_DIR="${1:?remote app dir is required}"
SSH_USER="${2:-}"

export DEBIAN_FRONTEND=noninteractive

install -d -m 0755 \
  "${REMOTE_APP_DIR}" \
  "${REMOTE_APP_DIR}/config" \
  "${REMOTE_APP_DIR}/state" \
  "${REMOTE_APP_DIR}/logs" \
  "${REMOTE_APP_DIR}/state/rollback" \
  "${REMOTE_APP_DIR}/docker/wireguard-go"

if ! command -v docker >/dev/null 2>&1; then
  if command -v apt-get >/dev/null 2>&1; then
    apt-get update
    apt-get install -y docker.io
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y docker
  elif command -v yum >/dev/null 2>&1; then
    yum install -y docker
  else
    echo "Unsupported package manager for Docker installation" >&2
    exit 1
  fi
fi

systemctl enable --now docker

if ! docker compose version >/dev/null 2>&1 && ! command -v docker-compose >/dev/null 2>&1; then
  if ! command -v curl >/dev/null 2>&1; then
    if command -v apt-get >/dev/null 2>&1; then
      apt-get update
      apt-get install -y curl
    elif command -v dnf >/dev/null 2>&1; then
      dnf install -y curl
    elif command -v yum >/dev/null 2>&1; then
      yum install -y curl
    else
      echo "Unsupported package manager for curl installation" >&2
      exit 1
    fi
  fi

  if command -v apt-get >/dev/null 2>&1; then
    apt-get install -y docker-compose-v2 || apt-get install -y docker-compose-plugin || apt-get install -y docker-compose || true
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y docker-compose-plugin || dnf install -y docker-compose || true
  elif command -v yum >/dev/null 2>&1; then
    yum install -y docker-compose-plugin || yum install -y docker-compose || true
  fi
fi

if ! docker compose version >/dev/null 2>&1 && ! command -v docker-compose >/dev/null 2>&1; then
  arch="$(uname -m)"
  case "${arch}" in
    x86_64|amd64)
      compose_arch="x86_64"
      ;;
    aarch64|arm64)
      compose_arch="aarch64"
      ;;
    *)
      echo "Unsupported architecture for manual Docker Compose install: ${arch}" >&2
      exit 1
      ;;
  esac

  install -d -m 0755 /usr/local/lib/docker/cli-plugins
  curl -fsSL \
    "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-${compose_arch}" \
    -o /usr/local/lib/docker/cli-plugins/docker-compose
  chmod 0755 /usr/local/lib/docker/cli-plugins/docker-compose
fi

if getent group docker >/dev/null 2>&1 && [[ -n "${SSH_USER}" ]] && id "${SSH_USER}" >/dev/null 2>&1; then
  usermod -aG docker "${SSH_USER}" || true
fi

if ! docker compose version >/dev/null 2>&1 && ! command -v docker-compose >/dev/null 2>&1; then
  echo "Docker Compose is still unavailable after the installation attempt" >&2
  exit 1
fi
