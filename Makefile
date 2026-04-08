SHELL := /bin/bash

.PHONY: preflight install-docker gen-client-keys deploy status fetch-server-pubkey render-client rollback uninstall validate all

preflight:
	bash scripts/remote_preflight.sh

install-docker:
	bash scripts/remote_install_docker.sh

gen-client-keys:
	bash scripts/local_generate_client_keys.sh

deploy:
	bash scripts/remote_deploy.sh

status:
	bash scripts/remote_status.sh

fetch-server-pubkey:
	bash scripts/remote_fetch_server_pubkey.sh

render-client:
	python3 scripts/render_clash_yaml.py

rollback:
	bash scripts/remote_rollback.sh

uninstall:
	bash scripts/remote_uninstall.sh

validate:
	bash -n scripts/*.sh docker/wireguard-go/*.sh remote/install/bootstrap.sh
	python3 -m py_compile scripts/*.py
	docker compose -f remote/compose.yaml.tmpl config || true
	@if command -v shellcheck >/dev/null 2>&1; then \
		shellcheck scripts/*.sh remote/install/bootstrap.sh docker/wireguard-go/*.sh; \
	fi

all: preflight gen-client-keys deploy status fetch-server-pubkey render-client
