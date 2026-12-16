#!/bin/bash
# versions.sh — every third-party version this tool installs, in one place.
# Source this file; do not run it.
#
# Images are written as tag@digest. The digest is what Docker pulls, so a tag
# that is moved upstream later cannot change what gets installed here.
#
# To raise a version: choose the new tag, read its digest with
#   docker buildx imagetools inspect <image>:<tag> | grep Digest
# and replace both parts. Then re-run the install on a test server first.

# https://hub.docker.com/r/vaultwarden/server
VAULTWARDEN_IMAGE="vaultwarden/server:1.37.5@sha256:4fe17f415f90087377d37c755e0ea3cf189dcc6794e49cdd2a9adbb4937d9e1f"

# https://hub.docker.com/r/ttionya/vaultwarden-backup
# A community image that reads the vault's data and holds the storage login:
# raise it deliberately.
VAULTWARDEN_BACKUP_IMAGE="ttionya/vaultwarden-backup:1.27.4@sha256:917ec40279817c7628a4686d306b5b24e13ae6ab8739a2ce4a9ff0f43031c764"

# https://hub.docker.com/r/sintan1729/chhoto-url
CHHOTO_IMAGE="sintan1729/chhoto-url:7.11.13@sha256:1547765ffdb9c688fd075043c9bf5b27d7f704e25817667988b2a198b8e060b6"

# Small helper image used to read and write the Chhoto database volume.
ALPINE_IMAGE="alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf"

# https://github.com/mikefarah/yq/releases — one checksum per processor type
# (the names are those printed by `dpkg --print-architecture`).
YQ_VERSION="v4.55.1"
YQ_SHA256_AMD64="6e92be74575f4a03255b0aff9f7fcba37071a26c955387d4f62ca21ed4e190e9"
YQ_SHA256_ARM64="69d0349df0e6b6bcedc7261d4672c09169505fbbbce277e4a20dcec8ee7580e9"
YQ_SHA256_ARMHF="178c3e68b015a32f4a1b90accb4cdc4fdb796bbcdc46249dcace5e661420f60e"

# Nextcloud All-in-One: its compose.yaml is fetched from this exact commit of
# https://github.com/nextcloud/all-in-one and checked against this SHA-256.
# The mastercontainer image inside that file stays on its own "latest" tag:
# AIO updates itself and its sibling containers, and expects to.
NEXTCLOUD_AIO_COMPOSE_COMMIT="f2d6b63fe27c16375a9ca97463b59a3055ee545d"
NEXTCLOUD_AIO_COMPOSE_SHA256="429cded8f0eb1ebb8beb87aee1d1d6213b1e36435a5ac9c3bffbea79ec6d16df"
