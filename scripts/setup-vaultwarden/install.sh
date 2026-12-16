#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
cd "$SCRIPT_DIR"

source ./commons/lib.sh
source ./commons/versions.sh
source ./setup-vaultwarden/vars.sh

VW_DATA_DIR="$(vw_data_dir)"
if ! container_exists '^vaultwarden$' && [ -e "${VW_DATA_DIR}/db.sqlite3" ]; then
    echo "Found an existing vault in ${VW_DATA_DIR}: using it."
    echo "(To start with an empty vault instead, move that folder away and run setup again.)"
fi

# The admin page is opened with this token. Vaultwarden accepts an Argon2 hash
# of it in place of the token itself, so what is stored in compose.yaml (and
# shown by `docker inspect`) cannot be used to sign in. The token itself is
# displayed once, at the end of the setup.
#
# VW_KEEP_ADMIN_TOKEN=yes (apply-backup-settings.sh): the hash already in
# compose.yaml is kept, so the token you have keeps working. VW_ADMIN_TOKEN
# then stays empty: there is no new token to show.
VW_ADMIN_TOKEN=""
VW_ADMIN_TOKEN_HASH=""
if [ "${VW_KEEP_ADMIN_TOKEN:-no}" = "yes" ] && [ -f setup-vaultwarden/compose.yaml ]; then
    VW_ADMIN_TOKEN_HASH="$(sed -n "s/^      ADMIN_TOKEN: '\(\$\$argon2.*\)'\$/\1/p" setup-vaultwarden/compose.yaml | head -n 1)"
fi
if [ -z "$VW_ADMIN_TOKEN_HASH" ]; then
    VW_ADMIN_TOKEN="$(openssl rand -hex 24)"
    command -v argon2 >/dev/null 2>&1 || sudo apt-get install -y -qq argon2
    VW_ADMIN_TOKEN_HASH="$(printf '%s' "$VW_ADMIN_TOKEN" | argon2 "$(openssl rand -base64 32)" -e -id -k 65540 -t 3 -p 4)"
    # Compose reads "$" as the start of a variable: each one is written "$$".
    VW_ADMIN_TOKEN_HASH="$(compose_escape "$VW_ADMIN_TOKEN_HASH")"
fi
export VW_ADMIN_TOKEN

sudo tee setup-vaultwarden/compose.yaml > /dev/null <<EOF
name: vaultwarden
services:
  vaultwarden:
    image: ${VAULTWARDEN_IMAGE}
    container_name: vaultwarden
    restart: unless-stopped
    environment:
      DOMAIN: "https://${VAULTWARDEN_FQDN}"
      ADMIN_TOKEN: '${VW_ADMIN_TOKEN_HASH}'
      SIGNUPS_ALLOWED: false
      LOG_FILE: /data/vaultwarden.log
    volumes:
      - ${VW_DATA_DIR}:/data/
    ports:
      - 127.0.0.1:8000:80
EOF
sudo chmod 600 setup-vaultwarden/compose.yaml

if [ -n "${VW_BACKUP_MOUNT:-}" ] && [ -n "${VW_BACKUP_ZIP_PASSWORD:-}" ]; then
    # Written so that the container receives the password exactly as it is in
    # .backup: "$" doubled for Compose, and inside single quotes for YAML
    # (where a quote is written twice). Unescaped, a password with a "$" in it
    # would lock the archives with something else than what restore.sh uses.
    VW_ZIP_PASSWORD_YAML="$(compose_escape "$VW_BACKUP_ZIP_PASSWORD")"
    VW_ZIP_PASSWORD_YAML="${VW_ZIP_PASSWORD_YAML//\'/\'\'}"
    sudo tee -a setup-vaultwarden/compose.yaml > /dev/null <<EOF

  vaultwarden-backup:
    image: ${VAULTWARDEN_BACKUP_IMAGE}
    container_name: vaultwarden-backup
    restart: unless-stopped
    volumes_from:
      - vaultwarden
    volumes:
      - vaultwarden-rclone-data:/config/
    environment:
      DATA_DIR: "/data"
      RCLONE_REMOTE_NAME: "VaultWardenBackup"
      RCLONE_REMOTE_DIR: "${VW_BACKUP_RCLONE_DIR:-/VaultWardenBackup}"
      CRON: "${VW_BACKUP_CRON:-0 2 * * *}"
      ZIP_PASSWORD: '${VW_ZIP_PASSWORD_YAML}'
      BACKUP_KEEP_DAYS: "${VW_BACKUP_KEEP_DAYS:-30}"
      TIMEZONE: "${VW_BACKUP_TZ:-UTC}"
      PING_URL: "${VW_BACKUP_CHECKIN_URL:-}"
    depends_on:
      - vaultwarden

volumes:
  vaultwarden-rclone-data:
    external: true
    name: vaultwarden-rclone-data
EOF
    docker volume create vaultwarden-rclone-data 2>/dev/null || true
fi

# Containers left by an earlier, unfinished run (or created when compose.yaml
# lived in another folder) would clash on their fixed names. Removing them
# loses nothing: the vault is in ${VW_DATA_DIR}, the storage login in its volume.
docker rm -f vaultwarden-backup vaultwarden >/dev/null 2>&1 || true

docker compose -f setup-vaultwarden/compose.yaml pull
docker compose -f setup-vaultwarden/compose.yaml up -d
