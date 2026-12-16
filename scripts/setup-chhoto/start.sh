#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."

# Load configuration (SERVER_IP, ACTION_CHHOTO, etc.)
source "$SCRIPT_DIR/../.install"
source "$SCRIPT_DIR/commons/local-lib.sh"

if [ -z "${SERVER_IP:-}" ]; then
    echo "Error: SERVER_IP is not set in .install"
    exit 1
fi

# "install" may come from .install; "uninstall" and "reinstall" only from the
# command line (./setup.sh uninstall chhoto), see commons/local-lib.sh.
ACTION="$(resolve_action chhoto "${ACTION_CHHOTO:-}")"

case "$ACTION" in
    uninstall)
        echo "=== Uninstalling Chhoto URL ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-chhoto/remove.sh'
        exit 0
        ;;
    reinstall)
        echo "=== Reinstalling Chhoto URL: running remove.sh ==="
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-chhoto/remove.sh'
        ;;
    install)
        # Asked first, on its own line: a failed question must stop here, not
        # fall through to a full install.
        STATE="$(install_state chhoto)" || exit 1
        case "$STATE" in
            complete)
                echo "Chhoto URL is already installed. Skipping."
                # Keep the nightly backup job in its current form.
                ssh root@"$SERVER_IP" 'bash ~/scripts/setup-chhoto/config-cron.sh'
                exit 0
                ;;
            partial)
                echo "Chhoto URL was only partly installed: finishing the install. Existing data is kept."
                ;;
            absent)
                ;;
        esac
        ;;
    *) echo "Error: ACTION_CHHOTO must be install (or empty). To remove: ./setup.sh uninstall chhoto"; exit 1 ;;
esac

# Launch setup
ssh root@"$SERVER_IP" 'bash ~/scripts/setup-chhoto/setup.sh'
