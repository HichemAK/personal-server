#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."

# Load configuration (SERVER_IP, ACTION_VAULTWARDEN, etc.)
source "$SCRIPT_DIR/../.install"
source "$SCRIPT_DIR/commons/local-lib.sh"

if [ -z "${SERVER_IP:-}" ]; then
    echo "Error: SERVER_IP is not set in .install"
    exit 1
fi

# "install" may come from .install; "uninstall" and "reinstall" only from the
# command line (./setup.sh uninstall vaultwarden), see commons/local-lib.sh.
ACTION="$(resolve_action vaultwarden "${ACTION_VAULTWARDEN:-}")"

case "$ACTION" in
    uninstall)
        echo "=== Uninstalling VaultWarden ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-vaultwarden/remove.sh'
        exit 0
        ;;
    reinstall)
        echo "=== Reinstalling VaultWarden: running remove.sh ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-vaultwarden/remove.sh'
        ;;
    install)
        # Asked first, on its own line: a failed question must stop here, not
        # fall through to a full install.
        STATE="$(install_state vaultwarden)" || exit 1
        case "$STATE" in
            complete)
                echo "VaultWarden is already installed. Skipping."
                # A password or schedule changed in .backup still has to reach
                # the container that makes the backups.
                ssh root@"$SERVER_IP" 'bash ~/scripts/setup-vaultwarden/apply-backup-settings.sh'
                exit 0
                ;;
            partial)
                echo "VaultWarden was only partly installed: finishing the install. Existing data is kept."
                ;;
            absent)
                ;;
        esac
        ;;
    *) echo "Error: ACTION_VAULTWARDEN must be install (or empty). To remove: ./setup.sh uninstall vaultwarden"; exit 1 ;;
esac

# Launch setup
ssh -t root@"$SERVER_IP" 'bash ~/scripts/setup-vaultwarden/setup.sh'
