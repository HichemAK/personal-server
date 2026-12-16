#!/bin/bash
# remove.sh — Remove Mailcow installation
set -euo pipefail

source ~/scripts/.install
source ~/scripts/commons/lib.sh

echo "=== Removing Mailcow ==="

# Not installed any more from this point, even if a step below fails.
unmark_installed mailcow

if [ -d /opt/mailcow-dockerized ]; then
    cd /opt/mailcow-dockerized
    docker compose down --remove-orphans 2>/dev/null || true
    cd /
else
    echo "/opt/mailcow-dockerized was not found: cleaning up whatever else is left of Mailcow."
fi

# After an install that stopped early there may be no volume yet: grep then
# finds nothing, and that must not end this script.
docker volume ls -q | { grep '^mailcowdockerized_' || true; } | xargs -r docker volume rm
echo "✓ Removed mailcow volumes"

rm -rf /opt/mailcow-dockerized
echo "✓ Removed /opt/mailcow-dockerized"

rm -f /etc/cron.d/mailcow-backup
echo "✓ Removed mailcow backup cron"

rm -f /etc/nginx/conf.d/mailcow.conf
rm -f /etc/letsencrypt/renewal-hooks/deploy/personal-server-mailcow.sh
echo "✓ Removed nginx config"

systemctl reload nginx 2>/dev/null || true

echo "✓ Mailcow removed"
