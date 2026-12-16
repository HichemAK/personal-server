#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
cd "$SCRIPT_DIR"

# Load configuration
source ~/scripts/.install
source ~/scripts/.backup
source ./commons/lib.sh
source ./commons/versions.sh

mark_started chhoto

./commons/install-docker.sh
./commons/install-nginx.sh
./commons/install-yq.sh

mkdir -p ~/scripts/setup-chhoto

# When this run finishes an earlier, interrupted one, keep the password that is
# already in use: older backups may be encrypted with it.
CHHOTO_PASSWORD=""
if [ -f ~/scripts/setup-chhoto/compose.yaml ]; then
    CHHOTO_PASSWORD="$(yq '.services.chhoto-url.environment.password // ""' ~/scripts/setup-chhoto/compose.yaml)"
fi
if [ -z "$CHHOTO_PASSWORD" ]; then
    CHHOTO_PASSWORD="$(openssl rand -base64 32 | tr -d '\n')"
fi

cat > ~/scripts/setup-chhoto/compose.yaml <<EOF
services:
  chhoto-url:
    image: ${CHHOTO_IMAGE}
    container_name: chhoto-url
    restart: unless-stopped
    tty: true
    ports:
      - "127.0.0.1:4567:4567"
    environment:
      password: ""
      site_url: https://${CHHOTO_FQDN}
      db_url: /db/urls.sqlite
      slug_style: ${CHHOTO_SLUG_STYLE:-Pair}
      redirect_method: PERMANENT
      use_wal_mode: "True"
    volumes:
      - chhoto-db:/db

volumes:
  chhoto-db:
    name: chhoto-db
EOF
chmod 600 ~/scripts/setup-chhoto/compose.yaml
# Written by yq, which quotes it as YAML needs. The value is in Compose's own
# spelling ("$" doubled): see compose_escape in commons/lib.sh.
CHHOTO_PASSWORD="$CHHOTO_PASSWORD" yq -i '.services.chhoto-url.environment.password = strenv(CHHOTO_PASSWORD)' \
    ~/scripts/setup-chhoto/compose.yaml

cd ~/scripts/setup-chhoto
docker compose pull
docker compose up -d
cd "$SCRIPT_DIR"

source ./setup-chhoto/config-nginx.sh
# Reload first: Nginx creates chhoto-access.log, which the jail then reads.
sudo systemctl reload nginx
./setup-chhoto/config-fail2ban.sh

./setup-chhoto/config-cron.sh

CREDS_FILE=/root/.credentials-chhoto
{
    echo "============ Chhoto URL ============"
    echo "  URL      : https://${CHHOTO_FQDN}"
    echo "  Password : $(compose_unescape "$CHHOTO_PASSWORD")"
} > "${CREDS_FILE}"
chmod 600 "${CREDS_FILE}"

# Last line: from here on, "install" treats Chhoto URL as installed.
mark_installed chhoto
