#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
cd "$SCRIPT_DIR"

# Load configuration
source ~/scripts/.install
source ~/scripts/.backup
source ./commons/lib.sh

mark_started mailcow

./commons/install-nginx.sh
./commons/install-docker.sh

sudo apt update
sudo apt install -y git openssl curl gawk coreutils grep jq

umask 0022

# Idempotency: skip clone if already present
if [ ! -d /opt/mailcow-dockerized ]; then
    cd /opt
    git clone https://github.com/mailcow/mailcow-dockerized
fi
cd /opt/mailcow-dockerized

# mailcow.conf holds the database passwords that generate_config.sh invents.
# When this run finishes an earlier, interrupted one, the databases may already
# exist with those passwords: generating new ones would lock Mailcow out of its
# own data. So the file is only generated when there is none.
if [ ! -f mailcow.conf ]; then
    # Export vars so generate_config.sh runs non-interactively
    export MAILCOW_HOSTNAME="${MAILCOW_FQDN}"
    export MAILCOW_TZ="${MAILCOW_TZ}"
    export MAILCOW_BRANCH="master"
    export ENABLE_IPV6=true
    export FORCE=1
    ./generate_config.sh
    # A new Mailcow: its admin account still has the well-known default
    # password, to be replaced further down.
    mkdir -p "$PS_STATE_DIR"
    touch "$PS_STATE_DIR/mailcow-admin-pending"
else
    echo "mailcow.conf already exists: keeping it (and the passwords in it)."
fi

# Bind to localhost only — Nginx will be the public-facing proxy
sed -i 's/^HTTP_BIND=.*/HTTP_BIND=127.0.0.1/' mailcow.conf
sed -i 's/^HTTP_PORT=.*/HTTP_PORT=8090/' mailcow.conf
sed -i 's/^HTTPS_BIND=.*/HTTPS_BIND=127.0.0.1/' mailcow.conf
sed -i 's/^HTTPS_PORT=.*/HTTPS_PORT=8443/' mailcow.conf
sed -i 's/^HTTP_REDIRECT=.*/HTTP_REDIRECT=n/' mailcow.conf
sed -i 's/^DOCKER_COMPOSE_VERSION=.*/DOCKER_COMPOSE_VERSION=native/' mailcow.conf
sed -i 's/^SKIP_CLAMD=.*/SKIP_CLAMD=y/' mailcow.conf

# if [ -n "${MAILCOW_DATA_DIR:-}" ]; then
#     sed -i "s|^MAILDIR_SUB=.*|MAILDIR_SUB=${MAILCOW_DATA_DIR}|" mailcow.conf
# fi

# Disable Mailcow's built-in Let's Encrypt
# sed -i 's/^SKIP_LETS_ENCRYPT=.*/SKIP_LETS_ENCRYPT=y/' mailcow.conf

# echo "You can change the /opt/mailcow-dockerized/mailcow.conf to configure MailCow."
# echo "Press Ctrl-C to continue..."
# trap ':' INT
# sleep infinity &
# wait $! || true
# trap - INT

docker compose pull
docker compose up -d

# Only for a Mailcow created by this run, or by a run that stopped before this
# line. On a Mailcow that is in use, the reset would replace the administrator's
# password and remove their second factor.
if [ -f "$PS_STATE_DIR/mailcow-admin-pending" ]; then
    ADMIN_CREDENTIALS="$(./helper-scripts/mailcow-reset-admin.sh)"
    rm -f "$PS_STATE_DIR/mailcow-admin-pending"
else
    ADMIN_CREDENTIALS="Admin account : left as it is (this Mailcow was already set up).
To reset it: cd /opt/mailcow-dockerized && ./helper-scripts/mailcow-reset-admin.sh"
fi

# echo "Visit https://127.0.0.1:9909/admin and change the admin password. The default credentials are 'admin' and 'moohoo' for username and password respectively."
# echo "Only then, press Ctrl-C to continue..."
# trap ':' INT
# sleep infinity &
# wait $! || true
# trap - INT

cd "$SCRIPT_DIR"
./setup-mailcow/config-cron.sh
source ./setup-mailcow/config-nginx.sh
sudo systemctl reload nginx

CREDS_FILE=/root/.credentials-mailcow
{
    echo "============ Mailcow ============"
    echo "Admin URL : https://${MAILCOW_FQDN}/admin"
    echo "${ADMIN_CREDENTIALS}"
} > "${CREDS_FILE}"
chmod 600 "${CREDS_FILE}"

# Last line: from here on, "install" treats Mailcow as installed.
mark_installed mailcow
