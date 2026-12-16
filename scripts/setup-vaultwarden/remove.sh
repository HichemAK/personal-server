#!/bin/bash
# remove.sh — Remove VaultWarden installation
set -euo pipefail

source ~/scripts/.install
source ~/scripts/commons/lib.sh
source ~/scripts/setup-vaultwarden/vars.sh

# Read the data folder while the container can still tell where it is.
VW_DATA_DIR="$(vw_data_dir)"

if ! container_exists '^vaultwarden$'; then
    echo "VaultWarden's container was not found: cleaning up whatever else is left of it."
fi

echo "=== Removing VaultWarden ==="

# Not installed any more from this point, even if a step below fails.
unmark_installed vaultwarden

docker stop vaultwarden-backup 2>/dev/null || true
docker rm vaultwarden-backup 2>/dev/null || true
docker stop vaultwarden 2>/dev/null || true
docker rm vaultwarden 2>/dev/null || true
echo "✓ Removed containers"

docker volume rm vaultwarden-rclone-data 2>/dev/null || true
echo "✓ Removed rclone config volume"

rm -f ~/scripts/setup-vaultwarden/compose.yaml
# compose.yaml lived in ~/scripts/ before it moved into this folder.
if grep -s 'vaultwarden/server' ~/scripts/compose.yaml >/dev/null; then
    rm -f ~/scripts/compose.yaml
fi
echo "✓ Removed compose.yaml"

# Only ever delete a real sub-folder such as /data/vw: never / or /data, and
# never a mounted drive (a vault kept at the top of the storage would take the
# backups with it).
if ! [[ "$VW_DATA_DIR" =~ ^/[^/]+/[^/]+ ]]; then
    echo "⚠ Not deleting '${VW_DATA_DIR}': it does not look like a data folder."
elif mountpoint -q "$VW_DATA_DIR" 2>/dev/null; then
    echo "⚠ Not deleting '${VW_DATA_DIR}': it is a mounted drive. Delete the vault files in it by hand."
else
    rm -rf "${VW_DATA_DIR:?}"
    echo "✓ Removed vault warden data (${VW_DATA_DIR})"
fi

# Vaults left by older versions of these scripts, in the other folders they
# used. Not deleted (nobody asked for that), but said: the next install adopts
# the first one it finds.
while IFS= read -r OTHER_DIR; do
    if [ "$OTHER_DIR" != "$VW_DATA_DIR" ] && [ -e "$OTHER_DIR/db.sqlite3" ]; then
        echo "⚠ An older vault remains in ${OTHER_DIR}. It was NOT deleted, and a later"
        echo "  install would use it. Delete or move that folder for an empty start."
    fi
done < <(vw_known_data_dirs)

rm -f /etc/nginx/conf.d/vaultwarden.conf
echo "✓ Removed nginx config"

rm -f /etc/fail2ban/filter.d/vaultwarden.local
rm -f /etc/fail2ban/jail.d/vaultwarden.local
rm -f /etc/logrotate.d/vaultwarden
fail2ban-client reload 2>/dev/null || true
echo "✓ Removed fail2ban jail"


systemctl reload nginx 2>/dev/null || true

echo "✓ VaultWarden removed"
