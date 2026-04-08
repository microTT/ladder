#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${SCRIPT_DIR}/lib.sh"

require_cmd ssh
load_deploy_config
ensure_safe_remote_app_dir

REPORT_PATH="${OUT_DIR}/remote-preflight-report.txt"
ENV_PREFIX="$(remote_env_assignments WG_LISTEN_PORT "${WG_LISTEN_PORT}")"

REPORT_CONTENT="$(
  ssh_cmd "${ENV_PREFIX}bash -seuo pipefail" <<'REMOTE'
docker_runner=""
compose_runner=""

if command -v docker >/dev/null 2>&1; then
  if docker info >/dev/null 2>&1; then
    docker_runner="docker"
  elif sudo -n docker info >/dev/null 2>&1; then
    docker_runner="sudo -n docker"
  fi
fi

if [[ -n "${docker_runner}" ]]; then
  if eval "${docker_runner} compose version" >/dev/null 2>&1; then
    compose_runner="${docker_runner} compose"
  elif command -v docker-compose >/dev/null 2>&1; then
    if docker-compose version >/dev/null 2>&1; then
      compose_runner="docker-compose"
    elif sudo -n docker-compose version >/dev/null 2>&1; then
      compose_runner="sudo -n docker-compose"
    fi
  fi
fi

has_sudo="no"
if sudo -n true >/dev/null 2>&1; then
  has_sudo="yes"
fi

port_status="free"
port_detail="none"
if ss -lunH | awk '{print $5}' | grep -Eq "(^|:)$WG_LISTEN_PORT$"; then
  port_status="in_use"
  port_detail="$(ss -lunH | awk -v p=":$WG_LISTEN_PORT" '$5 ~ p {print $0}' | paste -sd';' -)"
fi

tun_status="no"
if [[ -c /dev/net/tun ]]; then
  tun_status="yes"
fi

disk_free_kb="$(df -Pk / | awk 'NR == 2 { print $4 }')"
disk_free_human="$(df -Ph / | awk 'NR == 2 { print $4 }')"
default_iface="$(ip route show default 2>/dev/null | awk 'NR == 1 { print $5 }')"
public_ip="unavailable"

if command -v curl >/dev/null 2>&1; then
  token="$(curl -fsS -m 2 -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' 2>/dev/null || true)"
  if [[ -n "${token}" ]]; then
    public_ip="$(curl -fsS -m 2 -H "X-aws-ec2-metadata-token: ${token}" http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null || printf 'unavailable')"
  fi
fi

firewall_summary="none_detected"
if command -v ufw >/dev/null 2>&1; then
  firewall_summary="ufw:$(ufw status 2>/dev/null | head -n 1 || printf 'present')"
elif command -v nft >/dev/null 2>&1; then
  if sudo -n nft list ruleset >/dev/null 2>&1; then
    firewall_summary="nftables:$(sudo -n nft list ruleset | wc -l | tr -d ' ')_lines"
  else
    firewall_summary="nftables:present"
  fi
elif command -v iptables >/dev/null 2>&1; then
  if sudo -n iptables -S >/dev/null 2>&1; then
    firewall_summary="iptables:$(sudo -n iptables -S | wc -l | tr -d ' ')_lines"
  else
    firewall_summary="iptables:present"
  fi
fi

docker_status="missing"
if command -v docker >/dev/null 2>&1; then
  docker_status="$(docker --version 2>/dev/null || printf 'installed')"
fi

compose_status="missing"
if [[ -n "${compose_runner}" ]]; then
  compose_status="$(eval "${compose_runner} version" 2>/dev/null | head -n 1 || printf 'installed')"
fi

container_names="n/a"
if [[ -n "${docker_runner}" ]]; then
  container_names="$(eval "${docker_runner} ps --format '{{.Names}}'" | paste -sd, -)"
  [[ -n "${container_names}" ]] || container_names="none"
fi

risks=()
deploy_allowed="yes"

if [[ "${has_sudo}" != "yes" ]]; then
  risks+=("passwordless sudo unavailable")
  deploy_allowed="no"
fi

if [[ "${tun_status}" != "yes" ]]; then
  risks+=("/dev/net/tun missing")
  deploy_allowed="no"
fi

if [[ "${port_status}" != "free" ]]; then
  risks+=("UDP port ${WG_LISTEN_PORT} already in use")
  deploy_allowed="no"
fi

if [[ -z "${docker_runner}" ]]; then
  risks+=("Docker missing or inaccessible; run remote_install_docker.sh first")
  deploy_allowed="no"
fi

if [[ -z "${compose_runner}" ]]; then
  risks+=("Docker Compose missing or inaccessible; run remote_install_docker.sh first")
  deploy_allowed="no"
fi

if [[ "${disk_free_kb}" -lt 1048576 ]]; then
  risks+=("less than 1 GiB free on /")
  deploy_allowed="no"
fi

printf 'DEPLOY_ALLOWED=%s\n' "${deploy_allowed}"
printf 'HOSTNAME=%s\n' "$(hostname)"
printf 'OS_PRETTY_NAME=%s\n' "$(grep '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2- | tr -d '"')"
printf 'KERNEL=%s\n' "$(uname -r)"
printf 'REMOTE_USER=%s\n' "$(whoami)"
printf 'HAS_PASSWORDLESS_SUDO=%s\n' "${has_sudo}"
printf 'DOCKER_STATUS=%s\n' "${docker_status}"
printf 'DOCKER_COMPOSE_STATUS=%s\n' "${compose_status}"
printf 'WG_LISTEN_PORT=%s\n' "${WG_LISTEN_PORT}"
printf 'WG_PORT_STATUS=%s\n' "${port_status}"
printf 'WG_PORT_DETAIL=%s\n' "${port_detail}"
printf 'DEV_NET_TUN=%s\n' "${tun_status}"
printf 'DISK_FREE_ROOT=%s\n' "${disk_free_human}"
printf 'DEFAULT_INTERFACE=%s\n' "${default_iface:-unknown}"
printf 'PUBLIC_IP=%s\n' "${public_ip}"
printf 'DOCKER_CONTAINERS_RUNNING=%s\n' "${container_names}"
printf 'FIREWALL_SUMMARY=%s\n' "${firewall_summary}"
if ((${#risks[@]} == 0)); then
  printf 'RISKS=none\n'
else
  printf 'RISKS=%s\n' "$(printf '%s; ' "${risks[@]}" | sed 's/; $//')"
fi
REMOTE
)"

printf '%s\n' "${REPORT_CONTENT}" | tee "${REPORT_PATH}"
