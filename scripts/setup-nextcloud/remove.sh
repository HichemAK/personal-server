#!/bin/bash
# remove.sh — Remove Nextcloud installation
set -euo pipefail

source ~/scripts/.install
source ~/scripts/commons/lib.sh

mapfile -t NC_CONTAINERS < <(docker ps -a --format '{{.Names}}' | grep -E '^nextcloud-aio')

if [ ${#NC_CONTAINERS[@]} -eq 0 ]; then
    echo "No Nextcloud container was found: cleaning up whatever else is left of it."
fi

echo "=== Removing Nextcloud ==="

# Not installed any more from this point, even if a step below fails.
unmark_installed nextcloud

for container in "${NC_CONTAINERS[@]}"; do
    docker stop "$container" 2>/dev/null || true
    docker rm "$container" 2>/dev/null || true
    echo "✓ Removed container: $container"
done

# After an install that stopped early there may be no volume yet: grep then
# finds nothing, and that must not end this script.
docker volume ls -q | { grep '^nextcloud_aio_' || true; } | xargs -r docker volume rm
echo "✓ Removed nextcloud volumes"

rm -f ~/scripts/setup-nextcloud/compose.yaml

rm -f /etc/nginx/conf.d/nextcloud.conf
echo "✓ Removed nginx config"

rm -f /etc/fail2ban/filter.d/nextcloud.local
rm -f /etc/fail2ban/jail.d/nextcloud.local
fail2ban-client reload 2>/dev/null || true
echo "✓ Removed fail2ban jail"

systemctl reload nginx 2>/dev/null || true

echo "✓ Nextcloud removed"
