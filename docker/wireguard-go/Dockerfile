FROM alpine:3.20

RUN apk add --no-cache \
    bash \
    iproute2 \
    iptables \
    wireguard-go \
    wireguard-tools

WORKDIR /app

COPY entrypoint.sh /app/entrypoint.sh
COPY healthcheck.sh /app/healthcheck.sh

RUN chmod 0755 /app/entrypoint.sh /app/healthcheck.sh

EXPOSE 51820/udp

ENTRYPOINT ["/app/entrypoint.sh"]
