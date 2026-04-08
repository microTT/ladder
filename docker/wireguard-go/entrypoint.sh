#!/usr/bin/env bash
set -euo pipefail

log() {
  printf '[wireguard-entrypoint] %s\n' "$*" >&2
}

die() {
  log "ERROR: $*"
  exit 1
}

WG_INTERFACE="${WG_INTERFACE:-wg0}"
WG_SERVER_ADDR="${WG_SERVER_ADDR:?WG_SERVER_ADDR is required}"
WG_TUNNEL_CIDR="${WG_TUNNEL_CIDR:?WG_TUNNEL_CIDR is required}"
CONFIG_DIR="/app/config"
STATE_DIR="/app/state"
LOG_DIR="/app/logs"
WG_TEMPLATE_PATH="${CONFIG_DIR}/wg0.conf"
WG_EFFECTIVE_PATH="${STATE_DIR}/wg0.effective.conf"
SERVER_PRIVATE_KEY_PATH="${CONFIG_DIR}/server_private.key"
SERVER_PUBLIC_KEY_PATH="${CONFIG_DIR}/server_public.key"
WG_LOG_PATH="${LOG_DIR}/wireguard.log"
WG_PID=""
EGRESS_IFACE=""

cleanup_interface() {
  if ip link show "${WG_INTERFACE}" >/dev/null 2>&1; then
    ip link del "${WG_INTERFACE}" >/dev/null 2>&1 || true
  fi

  rm -f "/var/run/wireguard/${WG_INTERFACE}.sock" >/dev/null 2>&1 || true
}

remove_nat_rules() {
  if [[ -n "${EGRESS_IFACE}" ]]; then
    iptables -t nat -D POSTROUTING -s "${WG_TUNNEL_CIDR}" -o "${EGRESS_IFACE}" -j MASQUERADE >/dev/null 2>&1 || true
    iptables -D FORWARD -i "${WG_INTERFACE}" -o "${EGRESS_IFACE}" -j ACCEPT >/dev/null 2>&1 || true
    iptables -D FORWARD -i "${EGRESS_IFACE}" -o "${WG_INTERFACE}" -m state --state RELATED,ESTABLISHED -j ACCEPT >/dev/null 2>&1 || true
  fi
}

cleanup() {
  remove_nat_rules

  if [[ -n "${WG_PID}" ]] && kill -0 "${WG_PID}" >/dev/null 2>&1; then
    kill "${WG_PID}" >/dev/null 2>&1 || true
    wait "${WG_PID}" >/dev/null 2>&1 || true
  fi

  cleanup_interface
}

trap cleanup EXIT INT TERM

mkdir -p "${CONFIG_DIR}" "${STATE_DIR}" "${LOG_DIR}"
touch "${WG_LOG_PATH}"
chmod 0700 "${CONFIG_DIR}" "${STATE_DIR}" "${LOG_DIR}"

[[ -c /dev/net/tun ]] || die "/dev/net/tun is unavailable inside the container"
[[ -s "${WG_TEMPLATE_PATH}" ]] || die "Missing rendered WireGuard config template at ${WG_TEMPLATE_PATH}"

if [[ ! -s "${SERVER_PRIVATE_KEY_PATH}" ]]; then
  umask 077
  wg genkey > "${SERVER_PRIVATE_KEY_PATH}"
fi

wg pubkey < "${SERVER_PRIVATE_KEY_PATH}" > "${SERVER_PUBLIC_KEY_PATH}"
chmod 0600 "${SERVER_PRIVATE_KEY_PATH}" "${SERVER_PUBLIC_KEY_PATH}"

SERVER_PRIVATE_KEY="$(tr -d '\n' < "${SERVER_PRIVATE_KEY_PATH}")"
sed "s#__SERVER_PRIVATE_KEY__#${SERVER_PRIVATE_KEY}#g" "${WG_TEMPLATE_PATH}" > "${WG_EFFECTIVE_PATH}"
chmod 0600 "${WG_EFFECTIVE_PATH}"

cleanup_interface

LOG_LEVEL="${LOG_LEVEL:-info}" wireguard-go -f "${WG_INTERFACE}" >>"${WG_LOG_PATH}" 2>&1 &
WG_PID="$!"

for _ in 1 2 3 4 5 6 7 8 9 10; do
  if ip link show "${WG_INTERFACE}" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

ip link show "${WG_INTERFACE}" >/dev/null 2>&1 || die "wireguard-go did not create ${WG_INTERFACE}"

wg setconf "${WG_INTERFACE}" "${WG_EFFECTIVE_PATH}"
ip addr replace "${WG_SERVER_ADDR}" dev "${WG_INTERFACE}"
ip link set up dev "${WG_INTERFACE}"

EGRESS_IFACE="$(ip route show default | awk 'NR == 1 { print $5 }')"
[[ -n "${EGRESS_IFACE}" ]] || die "Unable to detect container egress interface"

iptables -t nat -C POSTROUTING -s "${WG_TUNNEL_CIDR}" -o "${EGRESS_IFACE}" -j MASQUERADE >/dev/null 2>&1 || \
  iptables -t nat -A POSTROUTING -s "${WG_TUNNEL_CIDR}" -o "${EGRESS_IFACE}" -j MASQUERADE
iptables -C FORWARD -i "${WG_INTERFACE}" -o "${EGRESS_IFACE}" -j ACCEPT >/dev/null 2>&1 || \
  iptables -A FORWARD -i "${WG_INTERFACE}" -o "${EGRESS_IFACE}" -j ACCEPT
iptables -C FORWARD -i "${EGRESS_IFACE}" -o "${WG_INTERFACE}" -m state --state RELATED,ESTABLISHED -j ACCEPT >/dev/null 2>&1 || \
  iptables -A FORWARD -i "${EGRESS_IFACE}" -o "${WG_INTERFACE}" -m state --state RELATED,ESTABLISHED -j ACCEPT

wait "${WG_PID}"
