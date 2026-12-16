#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."

# Load configuration (SERVER_IP, ACTION_MAILCOW, etc.)
source "$SCRIPT_DIR/../.install"
source "$SCRIPT_DIR/commons/local-lib.sh"

if [ -z "${SERVER_IP:-}" ]; then
    echo "Error: SERVER_IP is not set in .install"
    exit 1
fi

# "install" may come from .install; "uninstall" and "reinstall" only from the
# command line (./setup.sh uninstall mailcow), see commons/local-lib.sh.
ACTION="$(resolve_action mailcow "${ACTION_MAILCOW:-}")"

case "$ACTION" in
    uninstall)
        echo "=== Uninstalling Mailcow ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-mailcow/remove.sh'
        exit 0
        ;;
    reinstall)
        echo "=== Reinstalling Mailcow: running remove.sh ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-mailcow/remove.sh'
        ;;
    install)
        # Asked first, on its own line: a failed question must stop here, not
        # fall through to a full install.
        STATE="$(install_state mailcow)" || exit 1
        case "$STATE" in
            complete)
                echo "Mailcow is already installed. Skipping."
                # Keep the nightly backup job in its current form.
                ssh root@"$SERVER_IP" 'bash ~/scripts/setup-mailcow/config-cron.sh'
                exit 0
                ;;
            partial)
                echo "Mailcow was only partly installed: finishing the install. Existing data is kept."
                ;;
            absent)
                ;;
        esac
        ;;
    *) echo "Error: ACTION_MAILCOW must be install (or empty). To remove: ./setup.sh uninstall mailcow"; exit 1 ;;
esac

# Launch setup
ssh -t root@"$SERVER_IP" 'bash ~/scripts/setup-mailcow/setup.sh'
