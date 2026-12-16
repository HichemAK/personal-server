#!/bin/bash
# apply-backup-settings.sh — make the backup container of an installed
# VaultWarden use what .backup says today.
#
# "install" skips a service that is already installed. Without this script a
# password or schedule changed in .backup would never reach the container that
# makes the backups, while restore.sh would already be using the new password.
# start.sh runs it on every setup; it does nothing when nothing changed.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
cd "$SCRIPT_DIR"

source ~/scripts/.install
source ~/scripts/.backup
source ./commons/lib.sh
source ./commons/versions.sh
source ./setup-vaultwarden/vars.sh

# Backups switched off in .backup: nothing to bring in line.
[ -n "${VW_BACKUP_MOUNT:-}" ] || exit 0
[ -n "${VW_BACKUP_ZIP_PASSWORD:-}" ] \
    || die "VW_BACKUP_MOUNT is set in .backup but VW_BACKUP_ZIP_PASSWORD is empty."
container_exists '^vaultwarden$' || exit 0

# running_env <NAME> — the value the backup container was started with.
RUNNING_ENV="$(docker inspect vaultwarden-backup \
    --format '{{range .Config.Env}}{{println .}}{{end}}' 2>/dev/null || true)"
running_env() {
    printf '%s\n' "$RUNNING_ENV" | sed -n "s/^$1=//p" | head -n 1
}

CHANGED=""
differs() {
    if [ "$(running_env "$1")" != "$2" ]; then
        CHANGED="$CHANGED $1"
    fi
}

if [ -z "$RUNNING_ENV" ]; then
    CHANGED=" (no backup container yet)"
else
    differs ZIP_PASSWORD      "${VW_BACKUP_ZIP_PASSWORD}"
    differs RCLONE_REMOTE_DIR "${VW_BACKUP_RCLONE_DIR:-/VaultWardenBackup}"
    differs CRON              "${VW_BACKUP_CRON:-0 2 * * *}"
    differs BACKUP_KEEP_DAYS  "${VW_BACKUP_KEEP_DAYS:-30}"
    differs TIMEZONE          "${VW_BACKUP_TZ:-UTC}"
    differs PING_URL          "${VW_BACKUP_CHECKIN_URL:-}"
fi

[ -n "$CHANGED" ] || exit 0

echo "=== VaultWarden: .backup changed since the backup container was started ==="
echo "Changed:${CHANGED}"
echo "Recreating the containers with the new settings (the vault itself is not touched)."

OLD_ZIP_PASSWORD="$(running_env ZIP_PASSWORD)"

# Same code as an install, except that the admin token already in use is kept.
VW_KEEP_ADMIN_TOKEN=yes
source ./setup-vaultwarden/install.sh
./setup-vaultwarden/config-backup.sh

# install.sh had to make a new admin token (compose.yaml written by an older
# version of these scripts): show it at the end of setup, like after an install.
if [ -n "${VW_ADMIN_TOKEN:-}" ]; then
    vw_write_credentials
fi

if [ -n "$OLD_ZIP_PASSWORD" ] && [ "$OLD_ZIP_PASSWORD" != "$VW_BACKUP_ZIP_PASSWORD" ]; then
    echo ""
    echo "⚠ The archive password changed. Archives made until today open only with"
    echo "  the previous password: keep it. restore.sh asks for it when it is needed."
    OLD_SUM="$(printf '%s' "$OLD_ZIP_PASSWORD" | sha256sum | cut -d' ' -f1)"
    if [ "$OLD_SUM" = "$VW_PUBLISHED_PASSWORD_SHA256" ]; then
        echo "  The previous password was the one .backup.example was published with:"
        echo "  those archives can be opened by anyone who reaches the storage. Delete"
        echo "  them from '${VW_BACKUP_RCLONE_DIR:-/VaultWardenBackup}' once a new backup has been made."
    fi
fi

echo "✓ VaultWarden backup settings applied"
