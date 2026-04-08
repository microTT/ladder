#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib.sh
source "${SCRIPT_DIR}/lib.sh"

load_deploy_config

PRIVATE_KEY_PATH="${CLIENT_SECRET_DIR}/client_private.key"
PUBLIC_KEY_PATH="${CLIENT_SECRET_DIR}/client_public.key"
HELPER_IMAGE="${DOCKER_IMAGE_NAME}:${DOCKER_IMAGE_TAG}"
OPENSSL_TMP_DIR=""

cleanup() {
  if [[ -n "${OPENSSL_TMP_DIR}" && -d "${OPENSSL_TMP_DIR}" ]]; then
    rm -rf "${OPENSSL_TMP_DIR}"
  fi
}

trap cleanup EXIT

mkdir -p "${CLIENT_SECRET_DIR}"

if [[ -f "${PRIVATE_KEY_PATH}" || -f "${PUBLIC_KEY_PATH}" ]] && [[ "${FORCE:-0}" != "1" ]]; then
  die "Client key pair already exists at ${CLIENT_SECRET_DIR}. Re-run with FORCE=1 to overwrite."
fi

umask 077

if command -v wg >/dev/null 2>&1; then
  wg genkey > "${PRIVATE_KEY_PATH}"
  wg pubkey < "${PRIVATE_KEY_PATH}" > "${PUBLIC_KEY_PATH}"
elif command -v openssl >/dev/null 2>&1; then
  OPENSSL_TMP_DIR="$(mktemp -d "${OUT_DIR}/openssl-wgkey.XXXXXX")"
  openssl genpkey -algorithm X25519 -out "${OPENSSL_TMP_DIR}/client.pem" >/dev/null 2>&1
  openssl pkey -in "${OPENSSL_TMP_DIR}/client.pem" -text -noout > "${OPENSSL_TMP_DIR}/client.txt"
  python3 - "${OPENSSL_TMP_DIR}/client.txt" "${PRIVATE_KEY_PATH}" "${PUBLIC_KEY_PATH}" <<'PY'
import base64
import pathlib
import re
import sys


def extract_block(text: str, label: str, next_label: str | None) -> bytes:
    if next_label is None:
        pattern = rf"{label}:\s*([0-9a-f:\s]+)"
    else:
        pattern = rf"{label}:\s*([0-9a-f:\s]+?){next_label}:"

    match = re.search(pattern, text, flags=re.IGNORECASE | re.MULTILINE | re.DOTALL)
    if not match:
        raise SystemExit(f"Unable to extract {label} key material from openssl output")

    data = re.sub(r"[^0-9a-f]", "", match.group(1), flags=re.IGNORECASE)
    if len(data) != 64:
        raise SystemExit(f"Unexpected {label} key length in openssl output: {len(data)} hex chars")
    return bytes.fromhex(data)


text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
private_bytes = extract_block(text, "priv", "pub")
public_bytes = extract_block(text, "pub", None)

pathlib.Path(sys.argv[2]).write_text(base64.b64encode(private_bytes).decode("ascii") + "\n", encoding="utf-8")
pathlib.Path(sys.argv[3]).write_text(base64.b64encode(public_bytes).decode("ascii") + "\n", encoding="utf-8")
PY
elif command -v docker >/dev/null 2>&1; then
  docker build -t "${HELPER_IMAGE}" "${REPO_ROOT}/docker/wireguard-go" >/dev/null
  docker run --rm --entrypoint sh "${HELPER_IMAGE}" -c 'wg genkey' > "${PRIVATE_KEY_PATH}"
  docker run --rm -i --entrypoint sh "${HELPER_IMAGE}" -c 'wg pubkey' < "${PRIVATE_KEY_PATH}" > "${PUBLIC_KEY_PATH}"
else
  die "Neither wg, openssl, nor a usable docker setup is available locally for client key generation."
fi

chmod 0600 "${PRIVATE_KEY_PATH}" "${PUBLIC_KEY_PATH}"

printf 'Client private key: %s\n' "${PRIVATE_KEY_PATH}"
printf 'Client public key: %s\n' "${PUBLIC_KEY_PATH}"
