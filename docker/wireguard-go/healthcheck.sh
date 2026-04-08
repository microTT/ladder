#!/bin/sh
set -eu

WG_INTERFACE="${WG_INTERFACE:-wg0}"

ip link show "${WG_INTERFACE}" >/dev/null 2>&1
wg show "${WG_INTERFACE}" >/dev/null 2>&1
