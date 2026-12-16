#!/bin/bash
# remove.sh — Remove Chhoto URL installation
set -euo pipefail

source ~/scripts/commons/lib.sh

if ! container_exists '^chhoto-url$'; then
    echo "Chhoto URL's container was not found: cleaning up whatever else is left of it."
fi

echo "=== Removing Chhoto URL ==="

# Not installed any more from this point, even if a step below fails.
unmark_installed chhoto

cd ~/scripts/setup-chhoto
docker compose down -v 2>/dev/null || true
# In case compose.yaml was already gone: remove by name as well.
docker rm -f chhoto-url >/dev/null 2>&1 || true
docker volume rm chhoto-db >/dev/null 2>&1 || true
echo "✓ Removed container and database volume"

rm -f ~/scripts/setup-chhoto/compose.yaml
echo "✓ Removed compose.yaml"

rm -f /etc/nginx/conf.d/chhoto.conf
echo "✓ Removed nginx config"

rm -f /etc/cron.d/chhoto-backup
echo "✓ Removed backup cron"

rm -f /etc/fail2ban/filter.d/chhoto.local
rm -f /etc/fail2ban/jail.d/chhoto.local
fail2ban-client reload 2>/dev/null || true
echo "✓ Removed fail2ban jail"

systemctl reload nginx 2>/dev/null || true

echo "✓ Chhoto URL removed"
