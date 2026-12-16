#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
cd "$SCRIPT_DIR"

# Load configuration
source ~/scripts/.install
source ~/scripts/.backup
source ./commons/lib.sh
source ./setup-vaultwarden/vars.sh

mark_started vaultwarden

# Backups switched on without a password used to be skipped without a word.
if [ -n "${VW_BACKUP_MOUNT:-}" ] && [ -z "${VW_BACKUP_ZIP_PASSWORD:-}" ]; then
    die "VW_BACKUP_MOUNT is set in .backup but VW_BACKUP_ZIP_PASSWORD is empty. Choose a password (openssl rand -base64 32), keep a copy outside this server, and run setup again."
fi

./commons/install-docker.sh
./commons/install-nginx.sh

source ./setup-vaultwarden/install.sh

if [ -n "${VW_BACKUP_MOUNT:-}" ]; then
    ./setup-vaultwarden/config-backup.sh
fi

# Run, not sourced: the script ends itself early when the jail is switched off,
# and that must not end this install with it.
./setup-vaultwarden/config-fail2ban.sh
source ./setup-vaultwarden/config-nginx.sh
sudo systemctl reload nginx

vw_write_credentials

# Last line: from here on, "install" treats VaultWarden as installed.
mark_installed vaultwarden
