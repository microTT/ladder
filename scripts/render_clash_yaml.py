#!/usr/bin/env python3
from __future__ import annotations

import os
from pathlib import Path

from env_utils import load_env_files


REPO_ROOT = Path(__file__).resolve().parent.parent
DEPLOY_ENV = Path(os.environ.get("DEPLOY_ENV_FILE", REPO_ROOT / "config" / "deploy.env"))
CLIENT_ENV = Path(os.environ.get("CLIENT_ENV_FILE", REPO_ROOT / "config" / "client.env"))
SERVER_PUBLIC_KEY_PATH = REPO_ROOT / "out" / "server_public.key"


def yaml_quote(value: str) -> str:
    escaped = value.replace("\\", "\\\\").replace('"', '\\"')
    return f'"{escaped}"'


def read_env() -> dict[str, str]:
    env_paths = [str(DEPLOY_ENV)]
    if CLIENT_ENV.exists():
        env_paths.append(str(CLIENT_ENV))
    return load_env_files(env_paths)


def required(values: dict[str, str], key: str) -> str:
    value = values.get(key, "").strip()
    if not value:
        raise SystemExit(f"Missing required value: {key}")
    return value


def build_proxy_lines(name: str, server: str, port: str, tunnel_ip: str, private_key: str, public_key: str, allowed_ips: list[str], keepalive: str) -> list[str]:
    lines = [
        "proxies:",
        f"  - name: {yaml_quote(name)}",
        "    type: wireguard",
        f"    server: {yaml_quote(server)}",
        f"    port: {port}",
        f"    ip: {yaml_quote(tunnel_ip)}",
        f"    private-key: {yaml_quote(private_key)}",
        f"    public-key: {yaml_quote(public_key)}",
        "    allowed-ips:",
    ]
    lines.extend(f"      - {yaml_quote(item)}" for item in allowed_ips)
    lines.extend(
        [
            "    udp: true",
            f"    persistent-keepalive: {keepalive}",
        ]
    )
    return lines


def main() -> None:
    values = read_env()
    client_name = required(values, "CLIENT_NAME")
    ssh_host = required(values, "SSH_HOST")
    wg_listen_port = required(values, "WG_LISTEN_PORT")
    tunnel_ip = required(values, "WG_CLIENT_IP").split("/", 1)[0]
    keepalive = required(values, "WG_PERSISTENT_KEEPALIVE")

    client_private_key_path = REPO_ROOT / ".secrets" / "client" / client_name / "client_private.key"
    if not client_private_key_path.exists():
        raise SystemExit(f"Missing client private key: {client_private_key_path}")
    if not SERVER_PUBLIC_KEY_PATH.exists():
        raise SystemExit(f"Missing server public key: {SERVER_PUBLIC_KEY_PATH}")

    private_key = client_private_key_path.read_text(encoding="utf-8").strip()
    public_key = SERVER_PUBLIC_KEY_PATH.read_text(encoding="utf-8").strip()
    allowed_ips = [item.strip() for item in required(values, "WG_CLIENT_ALLOWED_IPS").split(",") if item.strip()]

    node_lines = build_proxy_lines(
        name=client_name,
        server=ssh_host,
        port=wg_listen_port,
        tunnel_ip=tunnel_ip,
        private_key=private_key,
        public_key=public_key,
        allowed_ips=allowed_ips,
        keepalive=keepalive,
    )

    full_lines = [
        "mixed-port: 7890",
        "allow-lan: false",
        "mode: rule",
        "log-level: info",
        "",
        *node_lines,
        "",
        "proxy-groups:",
        '  - name: "private-wg"',
        "    type: select",
        "    proxies:",
        f"      - {yaml_quote(client_name)}",
        "",
        "rules:",
        "  - MATCH,private-wg",
    ]

    out_dir = REPO_ROOT / "out"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "clash-node.yaml").write_text("\n".join(node_lines) + "\n", encoding="utf-8")
    (out_dir / "clash-full.yaml").write_text("\n".join(full_lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
