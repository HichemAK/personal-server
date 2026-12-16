#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
cd "$SCRIPT_DIR"

# Load configuration
source ~/scripts/.install
source ~/scripts/.backup
source ./commons/lib.sh
source ./commons/versions.sh

mark_started nextcloud

./commons/install-nginx.sh
./commons/install-docker.sh

source ./setup-nextcloud/config-nginx.sh
sudo systemctl reload nginx

./commons/install-yq.sh
cd setup-nextcloud

# Fetched from one fixed commit and checked, not from whatever the main branch
# holds on the day of the install. To move to a newer one: commons/versions.sh
curl -fsSL "https://raw.githubusercontent.com/nextcloud/all-in-one/${NEXTCLOUD_AIO_COMPOSE_COMMIT}/compose.yaml" -o compose.yaml
if ! echo "${NEXTCLOUD_AIO_COMPOSE_SHA256}  compose.yaml" | sha256sum -c - >/dev/null; then
    rm -f compose.yaml
    die "Nextcloud's compose.yaml does not match the checksum in commons/versions.sh. Not using it."
fi
yq -i '(.services.nextcloud-aio-mastercontainer.ports[] | select(. == "*8080:8080*")) = "127.0.0.1:8080:8080"' compose.yaml
yq -i 'del(.services.nextcloud-aio-mastercontainer.ports[] | select(. == "*80:80*"))' compose.yaml
yq -i 'del(.services.nextcloud-aio-mastercontainer.ports[] | select(. == "*8443:8443*"))' compose.yaml

if [ -n "${NC_BORG_RETENTION_POLICY:-}" ]; then
    NC_BORG_RETENTION_POLICY="$NC_BORG_RETENTION_POLICY" \
        yq -i '.services.nextcloud-aio-mastercontainer.environment.BORG_RETENTION_POLICY = strenv(NC_BORG_RETENTION_POLICY)' override.yaml
fi
docker compose -f compose.yaml -f override.yaml up -d
cd ../

echo "IMPORTANT:"
echo "=========="
echo "Visit https://127.0.0.1:9909 for further instructions"
echo "Once you login in with you admin account in $NEXTCLOUD_FQDN, press Ctrl-C to continue..."

trap ':' INT
sleep infinity &
wait $! || true
trap - INT

source ./setup-nextcloud/config-nextcloud.sh

# After the first start, not before: the jail reads nextcloud.log, which only
# exists once Nextcloud itself has been started from the AIO interface.
./setup-nextcloud/config-fail2ban.sh

# From here on, "install" treats Nextcloud as installed.
mark_installed nextcloud

# ./commons/toggle-ssh-forwarding.sh no

# ./commons/port-traffic.sh allow 8080
