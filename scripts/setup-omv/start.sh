#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."

# Load configuration (SERVER_IP, ACTION_OMV, etc.)
source "$SCRIPT_DIR/../.install"
source "$SCRIPT_DIR/commons/local-lib.sh"

if [ -z "${SERVER_IP:-}" ]; then
    echo "Error: SERVER_IP is not set in .install"
    exit 1
fi

# "install" may come from .install; "uninstall" and "reinstall" only from the
# command line (./setup.sh uninstall omv), see commons/local-lib.sh.
ACTION="$(resolve_action omv "${ACTION_OMV:-}")"

case "$ACTION" in
    uninstall)
        echo "=== Uninstalling OpenMediaVault ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-omv/remove.sh'
        exit 0
        ;;
    reinstall)
        echo "=== Reinstalling OpenMediaVault: running remove.sh ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-omv/remove.sh'
        ;;
    install)
        # Asked first, on its own line: a failed question must stop here, not
        # fall through to a full install.
        STATE="$(install_state omv)" || exit 1
        case "$STATE" in
            complete)
                echo "OpenMediaVault is already installed. Skipping."
                exit 0
                ;;
            partial)
                echo "OpenMediaVault was only partly installed: finishing the install. Existing data is kept."
                ;;
            absent)
                ;;
        esac
        ;;
    *) echo "Error: ACTION_OMV must be install (or empty). To remove: ./setup.sh uninstall omv"; exit 1 ;;
esac

# Activate SSH forwarding
ssh root@"$SERVER_IP" '~/scripts/commons/toggle-ssh-forwarding.sh yes'

# Launch setup
ssh -t -L 9909:localhost:80 root@"$SERVER_IP" 'bash ~/scripts/setup-omv/setup.sh'
