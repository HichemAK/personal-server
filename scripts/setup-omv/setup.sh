#!/bin/bash
# Setup Script
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
cd "$SCRIPT_DIR"

# Load configuration
source ~/scripts/.install
source ./commons/lib.sh

mark_started omv

# Install packages
sudo apt-get update
sudo apt-get install ufw -y

# Blocking everything except SSH
echo "🔒 Blocking all access except SSH..."
sudo ufw allow 22/tcp
sudo ufw --force enable
echo "✓ Firewall enabled - only SSH accessible"
echo ""

# Setup openmediavault
./setup-omv/install-omv.sh

# install-omv.sh carries on after a failed command, so look at the result.
dpkg -s openmediavault >/dev/null 2>&1 \
    || die "the openmediavault package is not installed: the install did not finish. Run setup again."

# From here on, "install" treats OpenMediaVault as installed.
mark_installed omv
