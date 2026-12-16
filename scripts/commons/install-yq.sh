#!/bin/bash
# install-yq.sh — install one fixed version of yq and check its SHA-256.
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/versions.sh"

if command -v yq >/dev/null 2>&1 && yq --version 2>/dev/null | grep -F "version ${YQ_VERSION}" >/dev/null; then
    echo "yq ${YQ_VERSION} already installed!"
    exit 0
fi

ARCH="$(dpkg --print-architecture)"
case "$ARCH" in
    amd64) ASSET=yq_linux_amd64; SUM="$YQ_SHA256_AMD64" ;;
    arm64) ASSET=yq_linux_arm64; SUM="$YQ_SHA256_ARM64" ;;
    armhf) ASSET=yq_linux_arm;   SUM="$YQ_SHA256_ARMHF" ;;
    *)
        echo "Error: no yq build is pinned for the '${ARCH}' architecture. Add one to commons/versions.sh." >&2
        exit 1
        ;;
esac

command -v curl >/dev/null 2>&1 || apt-get install -y -qq curl ca-certificates

TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

curl -fsSL "https://github.com/mikefarah/yq/releases/download/${YQ_VERSION}/${ASSET}" -o "$TMP"
if ! echo "${SUM}  ${TMP}" | sha256sum -c - >/dev/null; then
    echo "Error: the downloaded ${ASSET} ${YQ_VERSION} does not match the checksum in commons/versions.sh. Not installing it." >&2
    exit 1
fi

install -m 0755 "$TMP" /usr/local/bin/yq
echo "✓ yq ${YQ_VERSION} installed (${ARCH}, checksum verified)"
