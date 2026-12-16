#!/usr/bin/env bash
# VPS Security Setup — upgrades, Cockpit, Fail2Ban, SSH
# Configure options in ~/scripts/.security before running.
# Needs to be idempotent

set -euo pipefail

[[ $EUID -ne 0 ]] && echo "Run as root." && exit 1

source ~/scripts/.security

AUTO_UPGRADES="${AUTO_UPGRADES:-unattended}"
UPGRADE_PERIOD="${UPGRADE_PERIOD:-1}"
IGNORE_IPS="${IGNORE_IPS:-}"
BANTIME="${BANTIME:-3600}"
MAXRETRY="${MAXRETRY:-3}"
FINDTIME="${FINDTIME:-600}"
NGINX_JAIL="${NGINX_JAIL:-no}"
UPGRADE_ORIGINS="${UPGRADE_ORIGINS:-known}"
RECIDIVE_FINDTIME="${RECIDIVE_FINDTIME:-604800}"
AUTO_REBOOT="${AUTO_REBOOT:-no}"
AUTO_REBOOT_TIME="${AUTO_REBOOT_TIME:-04:30}"
SSH_PASSWORD_LOGIN="${SSH_PASSWORD_LOGIN:-no}"

# --- Upgrades ---
echo "==> Updating package lists..."
apt-get update -qq

if [[ "$AUTO_UPGRADES" != "no" ]]; then
    # 'yes'        → always run apt-get upgrade when this script is invoked
    # 'unattended' → run apt-get upgrade once (first time only, guarded by sentinel)
    if [[ "$AUTO_UPGRADES" == "yes" ]] || \
       [[ "$AUTO_UPGRADES" == "unattended" ]]; then
        echo "==> Applying all pending upgrades..."
        apt-get upgrade -y -qq
    fi

    echo "==> Configuring unattended-upgrades..."
    apt-get install -y -qq unattended-upgrades

    cat > /etc/apt/apt.conf.d/20auto-upgrades <<EOF
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::Unattended-Upgrade "${UPGRADE_PERIOD}";
APT::Periodic::AutocleanInterval "7";
EOF

    # Which package sources may be upgraded without anyone watching.
    #   known  → the distribution's own packages and security fixes, plus the
    #            two repositories these scripts add: Docker's and nginx.org's.
    #            Their security fixes arrive no other way. [default]
    #   distro → the distribution only. Docker and Nginx are then raised when
    #            you run setup (AUTO_UPGRADES=yes) or by hand; choose this if a
    #            Docker upgrade restarting the containers at night is unwelcome.
    #   all    → every source configured on the server, whatever it is
    #            (the previous behaviour).
    . /etc/os-release
    if [[ "$UPGRADE_ORIGINS" == "all" ]]; then
        ORIGINS='    "origin=*";'
    else
        if [[ "${ID:-}" == "ubuntu" ]]; then
            ORIGINS='    "origin=Ubuntu,archive=${distro_codename}";
    "origin=Ubuntu,archive=${distro_codename}-security";
    "origin=Ubuntu,archive=${distro_codename}-updates";'
        else
            ORIGINS='    "origin=Debian,codename=${distro_codename},label=Debian";
    "origin=Debian,codename=${distro_codename},label=Debian-Security";
    "origin=Debian,codename=${distro_codename}-security,label=Debian-Security";
    "origin=Debian,codename=${distro_codename}-updates";'
        fi
        if [[ "$UPGRADE_ORIGINS" != "distro" ]]; then
            ORIGINS="${ORIGINS}"'
    "origin=Docker";
    "origin=nginx";'
        fi
    fi

    # A kernel or library fix only takes effect after a restart. With
    # AUTO_REBOOT=yes the server restarts itself at AUTO_REBOOT_TIME, and only
    # when an upgrade asked for it.
    if [[ "$AUTO_REBOOT" == "yes" ]]; then REBOOT=true; else REBOOT=false; fi

    cat > /etc/apt/apt.conf.d/50unattended-upgrades <<EOF
Unattended-Upgrade::Origins-Pattern {
${ORIGINS}
};
Unattended-Upgrade::AutoFixInterruptedDpkg "true";
Unattended-Upgrade::MinimalSteps "true";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
Unattended-Upgrade::Automatic-Reboot "${REBOOT}";
Unattended-Upgrade::Automatic-Reboot-Time "${AUTO_REBOOT_TIME}";
EOF

    systemctl enable --now unattended-upgrades
    echo "✓ Unattended upgrades configured (period: every ${UPGRADE_PERIOD} day(s))"
fi

# --- Cockpit ---
echo "==> Installing Cockpit..."
apt install cockpit sscg -y -qq

mkdir -p /etc/cockpit
cat > /etc/cockpit/cockpit.conf <<EOF
[WebService]
Origins = https://localhost:9909 https://127.0.0.1:9909
AllowUnencrypted = false
[Session]
IdleTimeout = 15
EOF

mkdir -p /etc/systemd/system/cockpit.socket.d/
cat > /etc/systemd/system/cockpit.socket.d/listen.conf <<EOF
[Socket]
ListenStream=
ListenStream=127.0.0.1:9909
EOF

sed -i '/^root$/d' /etc/cockpit/disallowed-users 2>/dev/null || true

systemctl daemon-reload
systemctl enable cockpit.socket
systemctl restart cockpit.socket

# --- Fail2Ban ---
echo "==> Installing Fail2Ban..."
apt install fail2ban -y -qq

IGNORE="127.0.0.1/8 ::1${IGNORE_IPS:+ $IGNORE_IPS}"

{
    cat <<EOF
[DEFAULT]
ignoreip  = ${IGNORE}
bantime   = ${BANTIME}
findtime  = ${FINDTIME}
maxretry  = ${MAXRETRY}
backend   = systemd

[sshd]
enabled = true
EOF
    if [[ "$NGINX_JAIL" == "yes" ]]; then
        cat <<EOF

[nginx-http-auth]
enabled  = true
port     = http,https
logpath  = /var/log/nginx/error.log
EOF
    fi
    cat <<EOF

[recidive]
enabled    = true
# The default backend above is systemd, which ignores logpath. fail2ban writes
# its bans to this file, not to the journal, so this jail must read the file.
backend    = auto
logpath    = /var/log/fail2ban.log
banaction  = iptables-allports
bantime    = -1
# Two bans within this many seconds make the ban permanent. (This was -1, with
# which fail2ban counts no ban at all: the jail saw them and never acted.)
findtime   = ${RECIDIVE_FINDTIME}
maxretry   = 2
EOF
} > /etc/fail2ban/jail.local

touch /var/log/fail2ban.log
systemctl enable fail2ban
systemctl restart fail2ban

# --- SSH ---
# SSH_PASSWORD_LOGIN=no (default): keys only. A password can be guessed from
# anywhere on the internet; a key cannot. Cockpit is not affected: it checks
# the password itself, through the SSH tunnel.
#
# The setting goes in a drop-in that sshd reads before everything else, because
# for sshd the first value read wins (a provider file such as
# 50-cloud-init.conf would otherwise decide).
SSH_DROPIN=/etc/ssh/sshd_config.d/00-personal-server.conf

# True when root has an installed key AND this very session, or one just before
# it, came in from the same address with a key. Passwords are only switched off
# after that has been seen, so the change cannot lock you out.
root_key_login_seen() {
    [ -s /root/.ssh/authorized_keys ] || return 1
    local ip="${SSH_CLIENT:-}"
    ip="${ip%% *}"
    [ -n "$ip" ] || return 1
    journalctl _COMM=sshd _COMM=sshd-session --since "-30min" --no-pager 2>/dev/null \
        | grep -F "Accepted publickey for root from ${ip} " >/dev/null
}

write_ssh_dropin() {
    mkdir -p /etc/ssh/sshd_config.d
    if ! grep -Eq '^[[:space:]]*Include[[:space:]]+/etc/ssh/sshd_config\.d/\*\.conf' /etc/ssh/sshd_config; then
        sed -i '1i Include /etc/ssh/sshd_config.d/*.conf' /etc/ssh/sshd_config
    fi
    local previous=""
    if [ -f "$SSH_DROPIN" ]; then previous="$(cat "$SSH_DROPIN")"; fi
    cat > "$SSH_DROPIN"
    if sshd -t; then
        # The unit is "ssh" on Debian and Ubuntu, "sshd" elsewhere. With socket
        # activation there may be nothing to reload: each new connection reads
        # the file anyway.
        systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true
        return 0
    fi
    echo "✗ sshd rejected the new settings; putting the previous ones back." >&2
    if [ -n "$previous" ]; then
        printf '%s\n' "$previous" > "$SSH_DROPIN"
    else
        rm -f "$SSH_DROPIN"
    fi
    return 1
}

# ssh_accepts_passwords — true when sshd would still take a password.
# Asked twice: for the plain settings, and for root arriving from an outside
# address, because a "Match" block can say something else than the plain ones.
ssh_accepts_passwords() {
    local spec out asked=false
    for spec in "" "-C user=root,host=outside.invalid,addr=203.0.113.1,laddr=127.0.0.1,lport=22"; do
        # shellcheck disable=SC2086
        out="$(sshd -T $spec 2>/dev/null)" || continue
        asked=true
        grep -x 'passwordauthentication no' <<< "$out" >/dev/null || return 0
        grep -x 'kbdinteractiveauthentication no' <<< "$out" >/dev/null || return 0
    done
    # sshd would not say: do not claim that passwords are off.
    [ "$asked" = "true" ] || return 0
    return 1
}

if [[ "$SSH_PASSWORD_LOGIN" == "yes" ]]; then
    echo "==> Enabling SSH password authentication (SSH_PASSWORD_LOGIN=yes)..."
    write_ssh_dropin <<'EOF'
# Written by personal-server (commons/harden.sh). SSH_PASSWORD_LOGIN=yes
PasswordAuthentication yes
KbdInteractiveAuthentication yes
EOF
    echo "✓ SSH password authentication enabled (root itself still needs a key"
    echo "  unless PermitRootLogin says otherwise)"
elif root_key_login_seen; then
    echo "==> Restricting SSH to key logins..."
    if ssh_accepts_passwords; then
        echo "    Until now this server also accepted passwords over SSH. From now on"
        echo "    it accepts keys only, for every account. To keep passwords, set"
        echo "    SSH_PASSWORD_LOGIN=yes in .security and run setup again."
    fi
    write_ssh_dropin <<'EOF'
# Written by personal-server (commons/harden.sh). SSH_PASSWORD_LOGIN=no
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
EOF
    if ssh_accepts_passwords; then
        echo "✗ sshd still accepts passwords: another setting overrides ${SSH_DROPIN}." >&2
        echo "  Look for PasswordAuthentication, KbdInteractiveAuthentication and Match" >&2
        echo "  blocks in /etc/ssh/sshd_config and /etc/ssh/sshd_config.d/, then run setup" >&2
        echo "  again. To keep passwords on purpose: SSH_PASSWORD_LOGIN=yes in .security." >&2
        exit 1
    fi
    echo "✓ SSH accepts keys only"
else
    echo "⚠ SSH logins left unchanged: no key login for root was seen from your address"
    echo "  in the last 30 minutes, and switching passwords off could lock you out."
    echo "  Install your key (ssh-copy-id root@<server>), then run setup again."
fi

# --- Done ---
VPS_IP=$(hostname -I | awk '{print $1}')
echo ""
echo "=== Done ==="
echo "Cockpit:  ssh -L 9909:127.0.0.1:9909 root@${VPS_IP}"
echo "          then open https://127.0.0.1:9909"
echo "Fail2Ban: sudo fail2ban-client status sshd"
