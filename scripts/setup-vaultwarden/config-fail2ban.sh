#!/bin/bash
# config-fail2ban.sh — Install Vaultwarden fail2ban filter + jail drop-in.
# Requires harden.sh to have already installed and started fail2ban.
set -euo pipefail

source ~/scripts/.install
source ~/scripts/.security
source ~/scripts/setup-vaultwarden/vars.sh

VAULTWARDEN_JAIL="${VAULTWARDEN_JAIL:-no}"
[[ "$VAULTWARDEN_JAIL" != "yes" ]] && exit 0

cat > /etc/fail2ban/filter.d/vaultwarden.local <<'EOF'
[INCLUDES]
before = common.conf

[Definition]
failregex = ^.*?Username or password is incorrect\. Try again\. IP: <ADDR>\. Username:.*$
            ^.*?Invalid admin token\. IP: <ADDR>$
ignoreregex =
EOF

# Written by the container because of LOG_FILE in compose.yaml.
VW_LOG="$(vw_data_dir)/vaultwarden.log"

# fail2ban refuses to load a jail whose log file does not exist, and can then
# fail to start at all. Vaultwarden appends to the file once it is there.
mkdir -p "$(dirname "$VW_LOG")"
touch "$VW_LOG"

cat > /etc/fail2ban/jail.d/vaultwarden.local <<EOF
[vaultwarden]
enabled  = true
port     = http,https
filter   = vaultwarden
logpath  = ${VW_LOG}
backend  = auto
EOF

# Vaultwarden never trims its log.
cat > /etc/logrotate.d/vaultwarden <<EOF
${VW_LOG} {
    weekly
    rotate 8
    compress
    delaycompress
    missingok
    notifempty
    copytruncate
}
EOF

fail2ban-client reload
echo "✓ Vaultwarden fail2ban jail configured"
