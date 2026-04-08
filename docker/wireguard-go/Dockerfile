FROM debian:bookworm-slim

RUN set -eux; \
    echo 'deb http://deb.debian.org/debian bookworm-backports main' > /etc/apt/sources.list.d/bookworm-backports.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      bash \
      ca-certificates \
      iproute2 \
      iptables \
      wireguard-tools; \
    apt-get install -y --no-install-recommends -t bookworm-backports wireguard-go; \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY entrypoint.sh /app/entrypoint.sh
COPY healthcheck.sh /app/healthcheck.sh

RUN chmod 0755 /app/entrypoint.sh /app/healthcheck.sh

EXPOSE 51820/udp

ENTRYPOINT ["/app/entrypoint.sh"]
