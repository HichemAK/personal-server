#!/bin/bash
# install-docker.sh — install Docker Engine from Docker's signed package repository.
# (The get.docker.com script is, in Docker's own words, not recommended for
# production; it also installs whatever it decides on the day it runs.)
set -euo pipefail

if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    echo "docker already installed!"
    exit 0
fi

. /etc/os-release
case "${ID:-}" in
    debian|ubuntu) ;;
    *)
        echo "Error: install-docker.sh supports Debian and Ubuntu, not '${ID:-unknown}'." >&2
        exit 1
        ;;
esac

apt-get update -qq
apt-get install -y -qq ca-certificates curl

install -m 0755 -d /etc/apt/keyrings
curl -fsSL "https://download.docker.com/linux/${ID}/gpg" -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc

echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${ID} ${VERSION_CODENAME} stable" \
    > /etc/apt/sources.list.d/docker.list

apt-get update -qq
apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin

systemctl enable --now docker

echo "✓ Docker installed"
