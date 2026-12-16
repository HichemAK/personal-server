#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."

# Load configuration (SERVER_IP, ACTION_NEXTCLOUD, etc.)
source "$SCRIPT_DIR/../.install"
source "$SCRIPT_DIR/commons/local-lib.sh"

if [ -z "${SERVER_IP:-}" ]; then
    echo "Error: SERVER_IP is not set in .install"
    exit 1
fi

# "install" may come from .install; "uninstall" and "reinstall" only from the
# command line (./setup.sh uninstall nextcloud), see commons/local-lib.sh.
ACTION="$(resolve_action nextcloud "${ACTION_NEXTCLOUD:-}")"

case "$ACTION" in
    uninstall)
        echo "=== Uninstalling Nextcloud ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-nextcloud/remove.sh'
        exit 0
        ;;
    reinstall)
        echo "=== Reinstalling Nextcloud: running remove.sh ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-nextcloud/remove.sh'
        ;;
    install)
        # Asked first, on its own line: a failed question must stop here, not
        # fall through to a full install.
        STATE="$(install_state nextcloud)" || exit 1
        case "$STATE" in
            complete)
                echo "Nextcloud is already installed. Skipping."
                exit 0
                ;;
            partial)
                echo "Nextcloud was only partly installed: finishing the install. Existing data is kept."
                ;;
            absent)
                ;;
        esac
        ;;
    *) echo "Error: ACTION_NEXTCLOUD must be install (or empty). To remove: ./setup.sh uninstall nextcloud"; exit 1 ;;
esac

# Activate SSH forwarding
ssh root@"$SERVER_IP" '~/scripts/commons/toggle-ssh-forwarding.sh yes'

# Launch setup
ssh -t -L 9909:localhost:8080 root@"$SERVER_IP" 'bash ~/scripts/setup-nextcloud/setup.sh'
