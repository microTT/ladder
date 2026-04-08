# AGENTS.md

## Project goal

Implement a repository that can use a local SSH `.pem` key to connect to an existing AWS EC2 instance and deploy a **minimally invasive**, **Docker Compose managed**, **single-client WireGuard egress service** for Clash Verge / mihomo.

Read `docs/aws-wireguard-clash-design.md` first. Do not expand scope beyond that document.

## Highest-priority constraint

This repository is for a server that may already be running other applications.

Your default behavior must be:
- do preflight first,
- avoid touching existing apps,
- isolate this project under its own directory,
- prefer Docker Compose over host-level service installation,
- keep all changes reversible.

## Non-negotiable constraints

1. Do not implement an open proxy.
2. Do not add HTTP/SOCKS server software.
3. Do not expose SSH to `0.0.0.0/0` by default.
4. Do not upload or persist the client private key on the remote host.
5. Do not modify or stop existing containers unrelated to this project.
6. Do not edit existing compose files from other projects.
7. Do not reboot the server.
8. Do not run broad system upgrade commands.
9. Do not write outside the designated remote app directory unless explicitly required for Docker installation.
10. Prefer userspace WireGuard container flow over installing host-level WireGuard services.
11. Keep dependencies minimal:
    - Bash
    - Python stdlib only
    - OpenSSH
    - Docker / Docker Compose
12. Keep v1 single-client only.

## Remote path rules

Use these defaults unless the repo config says otherwise:
- Remote app dir: `/opt/private-wg-proxy`
- Local SSH key path: `.secrets/ssh/aws-server.pem`

Never delete or overwrite paths outside the project-owned remote app dir.

## Working style

1. Plan before editing.
2. Make small, reviewable changes.
3. Prefer repository scripts over one-off remote commands.
4. Every remote write action must be representable by a checked-in script.
5. After each stage, run the narrowest relevant validation commands.
6. When a validation command cannot run in the current environment, explain why.
7. Update README when behavior changes.
8. Never silently change architecture decisions from the design doc.

## Required validations

Run these whenever relevant:

```bash
bash -n scripts/*.sh
python3 -m py_compile scripts/*.py
```

If Docker files exist, also validate:

```bash
docker compose -f remote/compose.yaml.tmpl config || true
```

If shellcheck is installed, also run:

```bash
shellcheck scripts/*.sh
```

## Required execution order

1. Create repo skeleton.
2. Create `.gitignore` and secret-safe defaults.
3. Implement local config loading.
4. Implement `remote_preflight.sh` first.
5. Only after preflight passes, implement remote deployment.
6. Only after deployment exists, implement status and rollback.
7. Only after server public key retrieval exists, implement Clash YAML rendering.

## Security rules

- Client private key must stay local.
- `.gitignore` must exclude:
  - `.secrets/`
  - `out/`
  - `.terraform/`
  - `*.tfstate*`
- Remote host changes must be limited to this project’s directory and Docker-managed artifacts.
- Prefer bind mounts or named volumes only for project-owned directories.
- Do not use `privileged: true` unless the design doc explicitly allows it.
- Prefer publishing only one UDP port for WireGuard.

## Done criteria

The project is done only when:

1. Preflight report is generated before deployment.
2. Deployment uses repository-owned scripts.
3. Remote service is isolated in its own Docker Compose project.
4. Existing unrelated apps are not modified by this project.
5. Client keys are generated locally only.
6. Server public key can be fetched remotely.
7. Clash Verge / mihomo YAML can be rendered locally.
8. Rollback and uninstall only affect project-owned resources.
9. README documents setup, deploy, verify, rollback, and uninstall.
