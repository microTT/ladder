# private-wg-proxy

Repository for a minimally invasive, single-client WireGuard egress service managed by Docker Compose.

Scope is intentionally limited to the design in [docs/aws-wireguard-clash-design.md](/Users/microTT/Nothing/github/ladder/docs/aws-wireguard-clash-design.md):

- Mode A: optional Terraform + cloud-init for a dedicated EC2
- Mode B: SSH-driven deployment onto an existing EC2 under `/opt/private-wg-proxy`

The existing-EC2 path is the primary workflow. Terraform does not deploy the application; it only creates a separate instance and security boundary for the lower-risk dedicated-host option.

## Constraints

- No open proxy, no HTTP/SOCKS service, no obfuscation protocol
- Client private key is generated and stored locally only
- Remote writes stay inside the project-owned app directory, except Docker installation when explicitly requested
- Existing containers, compose files, and application directories are not modified
- Default SSH ingress for Terraform must be explicit and must not include `0.0.0.0/0`

## Repository Layout

```text
.
├── AGENTS.md
├── Makefile
├── README.md
├── cloud-init/
│   └── private-wg-proxy.yaml.tftpl
├── config/
│   ├── client.env.example
│   └── deploy.env.example
├── docker/
│   └── wireguard-go/
│       ├── Dockerfile
│       ├── entrypoint.sh
│       └── healthcheck.sh
├── docs/
│   └── aws-wireguard-clash-design.md
├── remote/
│   ├── compose.yaml.tmpl
│   ├── env.tmpl
│   ├── install/
│   │   └── bootstrap.sh
│   └── wg0.conf.tmpl
├── scripts/
│   ├── env_utils.py
│   ├── lib.sh
│   ├── local_generate_client_keys.sh
│   ├── remote_deploy.sh
│   ├── remote_fetch_server_pubkey.sh
│   ├── remote_install_docker.sh
│   ├── remote_preflight.sh
│   ├── remote_rollback.sh
│   ├── remote_status.sh
│   ├── remote_uninstall.sh
│   ├── render_clash_yaml.py
│   └── render_template.py
└── terraform/
    ├── main.tf
    ├── outputs.tf
    ├── terraform.tfvars.example
    ├── variables.tf
    └── versions.tf
```

## Local Prerequisites

- Bash
- Python 3 standard library only
- OpenSSH client
- Docker CLI if local key generation needs the container fallback
- For Terraform mode only: `terraform`

Copy the example config and place the SSH key locally:

```bash
cp config/deploy.env.example config/deploy.env
cp config/client.env.example config/client.env
mkdir -p .secrets/ssh
chmod 700 .secrets .secrets/ssh
mv /path/to/aws-server.pem .secrets/ssh/aws-server.pem
chmod 600 .secrets/ssh/aws-server.pem
```

Then edit `config/deploy.env`:

- `SSH_HOST`, `SSH_PORT`, `SSH_USER`, `SSH_KEY_PATH`
- `REMOTE_APP_DIR` if you intentionally need a non-default dedicated path
- `WG_LISTEN_PORT` if `51820/udp` conflicts
- `WG_SERVER_IP`, `WG_CLIENT_IP`, `WG_CLIENT_ALLOWED_IPS`
- `CLIENT_NAME`

`config/client.env` is optional and only overrides client-side fields.

## Mode B: Existing EC2 Workflow

1. Run preflight first.

```bash
make preflight
```

This writes [out/remote-preflight-report.txt](/Users/microTT/Nothing/github/ladder/out/remote-preflight-report.txt) and stops deployment if any of these fail:

- passwordless `sudo`
- `/dev/net/tun`
- Docker / Compose availability
- UDP port availability
- free disk threshold

2. Install Docker only if preflight says it is missing.

```bash
make install-docker
make preflight
```

On Linux hosts where a Compose package is unavailable from the distro repository, the installer falls back to Docker's documented manual CLI plugin layout under `/usr/local/lib/docker/cli-plugins/docker-compose`.

3. Generate the single client key pair locally.

```bash
make gen-client-keys
```

Keys are written under `.secrets/client/<CLIENT_NAME>/` and never uploaded except for the derived public key.

4. Deploy the isolated compose project.

```bash
make deploy
make status
```

Remote deployment stages:

- render local templates from `config/deploy.env`
- upload a staging bundle into `${REMOTE_APP_DIR}/.staging/current`
- back up the previous project-owned compose/config bundle into `${REMOTE_APP_DIR}/state/rollback`
- run `docker compose pull || true`, `build`, `up -d`

5. Fetch the server public key and render Clash Verge / mihomo YAML locally.

```bash
make fetch-server-pubkey
make render-client
```

Outputs:

- [out/server_public.key](/Users/microTT/Nothing/github/ladder/out/server_public.key)
- [out/server-info.txt](/Users/microTT/Nothing/github/ladder/out/server-info.txt)
- [out/clash-node.yaml](/Users/microTT/Nothing/github/ladder/out/clash-node.yaml)
- [out/clash-full.yaml](/Users/microTT/Nothing/github/ladder/out/clash-full.yaml)

6. If deployment must be reverted or fully removed:

```bash
make rollback
make uninstall
```

`rollback` restores the last project-owned compose/config backup. `uninstall` only tears down the compose stack and deletes `${REMOTE_APP_DIR}`.

## Mode A: Dedicated EC2 Workflow

Terraform is intentionally minimal. It creates:

- one EC2 instance
- one security group
- explicit SSH ingress from `ssh_allowed_cidrs`
- WireGuard UDP ingress from `wireguard_allowed_cidrs`
- cloud-init that prepares Docker and the remote app directory

Prepare a tfvars file:

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
```

Required values:

- `aws_region`
- `ami_id`
- `subnet_id`
- `vpc_id`
- `key_name`
- `ssh_allowed_cidrs`

Then:

```bash
terraform -chdir=terraform init
terraform -chdir=terraform plan
terraform -chdir=terraform apply
```

After apply:

1. read the public IP from Terraform outputs
2. update `config/deploy.env` to point `SSH_HOST` at that instance
3. run the same Mode B workflow: `preflight -> gen-client-keys -> deploy -> status -> fetch-server-pubkey -> render-client`

## Make Targets

```bash
make preflight
make install-docker
make gen-client-keys
make deploy
make status
make fetch-server-pubkey
make render-client
make rollback
make uninstall
make validate
make all
```

`make all` expands to the recommended Mode B happy path.

## Validation

The repository validation entrypoint is:

```bash
make validate
```

This runs:

```bash
bash -n scripts/*.sh docker/wireguard-go/*.sh remote/install/bootstrap.sh
python3 -m py_compile scripts/*.py
docker compose -f remote/compose.yaml.tmpl config || true
shellcheck scripts/*.sh remote/install/bootstrap.sh docker/wireguard-go/*.sh
```

The raw Compose template check is expected to warn if interpolation variables or `remote/.env` are not present yet. The deployment path uses rendered files, so the decisive validation is the generated bundle plus `make status` on the target host.

## Manual Verification

After `make deploy` and `make status`:

1. Confirm the remote compose project is healthy.

```bash
ssh -i .secrets/ssh/aws-server.pem -p "${SSH_PORT}" "${SSH_USER}@${SSH_HOST}" \
  'sudo docker compose -f /opt/private-wg-proxy/compose.yaml ps'
```

2. Confirm the UDP listener is present.

```bash
ssh -i .secrets/ssh/aws-server.pem -p "${SSH_PORT}" "${SSH_USER}@${SSH_HOST}" \
  'ss -lunp | grep 51820'
```

3. Confirm WireGuard state from inside the container.

```bash
ssh -i .secrets/ssh/aws-server.pem -p "${SSH_PORT}" "${SSH_USER}@${SSH_HOST}" \
  'sudo docker compose -f /opt/private-wg-proxy/compose.yaml exec -T wireguard wg show'
```

4. Ensure the EC2 security group allows `${WG_LISTEN_PORT}/udp` from the intended client source range.
5. Import [out/clash-full.yaml](/Users/microTT/Nothing/github/ladder/out/clash-full.yaml) into Clash Verge / mihomo.
6. Connect the node and verify:
   - the service reports a handshake in `wg show`
   - the client egress IP matches the EC2 public IP
   - unrelated containers on the host remain unchanged

## Notes

- The userspace container keeps host changes minimal, but it still consumes one UDP port and uses Docker-managed networking.
- If the host blocks `/dev/net/tun`, UDP publishing, or NAT behavior, stop and prefer the dedicated EC2 mode.
