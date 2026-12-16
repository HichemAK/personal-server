#!/bin/bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."

# Load .install from project root (one level above scripts/)
source "$SCRIPT_DIR/../.install"

if [ -z "${SERVER_IP:-}" ]; then
    echo "Error: SERVER_IP is not set. Please configure it in .install"
    exit 1
fi
IP="$SERVER_IP"

echo "Make sure the SSH access to your VM is granted password-less!"
echo "Connecting to $IP..."

# SSH protects you from an impostor by remembering the server's key. So the key
# is trusted once, at first contact, and a later change stops the run: what is
# sent next is .install and .backup, with every password in them.
# After rebuilding the server its key is new: say so with ./setup.sh --new-server
if [ "${PS_NEW_SERVER:-false}" = "true" ]; then
    echo "Forgetting the remembered key of $IP (--new-server)..."
    ssh-keygen -R "$IP" >/dev/null 2>&1 || true
fi

if ! ssh -o StrictHostKeyChecking=accept-new root@"$IP" true; then
    echo ""
    echo "Error: could not open an SSH session as root@$IP."
    echo "If the message above says the host identification HAS CHANGED and you"
    echo "have just rebuilt this server, run:  ./setup.sh --new-server"
    echo "If you did not rebuild it, stop here: something else is answering at that address."
    exit 1
fi

# The key this computer now trusts for the server. On a first contact, compare
# it with the fingerprint shown in your provider's console.
echo "Server key remembered by this computer:"
ssh-keygen -l -F "$IP" 2>/dev/null | grep -v '^#' | sed 's/^/    /' || true

ssh root@"$IP" "sudo apt update && sudo apt install rsync -y"

# Sync scripts to the remote server
rsync -avz "$SCRIPT_DIR/" root@"$IP":~/scripts

# Sync .install, .backup and .security (they live one level above scripts/)
rsync -avz "$SCRIPT_DIR/../.install" "$SCRIPT_DIR/../.backup" "$SCRIPT_DIR/../.security" root@"$IP":~/scripts/

ssh root@"$IP" 'sudo apt-get update && ~/scripts/commons/secure-folder.sh'

ssh root@"$IP" '~/scripts/commons/harden.sh'
