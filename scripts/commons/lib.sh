#!/bin/bash
# lib.sh — helpers shared by the scripts that run on the server.
# Source this file; do not run it.

# Small state kept on the server: which installs finished, how backups went.
PS_STATE_DIR=/var/lib/personal-server

die() {
    echo "Error: $*" >&2
    exit 1
}

# mount_var <slot> <FIELD> — print MOUNT_<slot>_<FIELD> from .install (empty if unset).
mount_var() {
    [[ "${1:-}" =~ ^[0-9]+$ ]] || die "a mount slot must be a number, got '${1:-}'"
    local name="MOUNT_${1}_${2}"
    printf '%s' "${!name:-}"
}

# require_mounted <dir> — stop unless <dir> is a mounted drive.
# A backup written to an unmounted mount point lands on the server's own disk:
# it is lost together with the server, and it slowly fills that disk.
require_mounted() {
    local dir="$1"
    [ -n "$dir" ] || die "no backup mount point given"
    if mountpoint -q "$dir" 2>/dev/null; then
        return 0
    fi
    if [ "${BACKUP_ALLOW_UNMOUNTED:-no}" = "yes" ]; then
        echo "Warning: ${dir} is not a mounted drive; continuing because BACKUP_ALLOW_UNMOUNTED=yes." >&2
        return 0
    fi
    die "${dir} is not mounted. Refusing to write a backup to the server's own disk. Mount the drive (bash ~/scripts/commons/run-mount.sh) and try again."
}

# require_backup_drive <slot> <dir> — require_mounted, except for a slot whose
# type is "none" in .install: that is a local folder chosen on purpose.
require_backup_drive() {
    case "$(mount_var "$1" TYPE)" in
        none|skip) return 0 ;;
    esac
    require_mounted "$2"
}

# issue_certificate <fqdn> — get a Let's Encrypt certificate through Nginx.
# certbot 2.x (Debian 12) refuses to register an account non-interactively
# unless it is given an address, or is told that there is none.
issue_certificate() {
    local fqdn="${1:-}"
    [ -n "$fqdn" ] || die "no domain given for the certificate"
    local -a contact
    if [ -n "${ACME_EMAIL:-}" ]; then
        contact=(-m "$ACME_EMAIL" --no-eff-email)
    else
        contact=(--register-unsafely-without-email)
    fi
    certbot certonly -d "$fqdn" --nginx --non-interactive --agree-tos \
        "${contact[@]}" --keep-until-expiring
}

# An install writes its mark in its last line. "install" then skips a service
# only when the mark is there, so a run that stopped halfway can be finished
# by running the same command again.
mark_installed() {
    mkdir -p "$PS_STATE_DIR/installed"
    date -u +%Y-%m-%dT%H:%M:%SZ > "$PS_STATE_DIR/installed/$1"
}

# First line of every setup.sh. A service that was started and never reached
# mark_installed is "partly installed", whatever its last run left behind.
mark_started() {
    mkdir -p "$PS_STATE_DIR/started"
    date -u +%Y-%m-%dT%H:%M:%SZ > "$PS_STATE_DIR/started/$1"
}

unmark_installed() {
    rm -f "$PS_STATE_DIR/installed/$1" "$PS_STATE_DIR/started/$1"
}

# Compose reads "$" in compose.yaml as the start of a variable; "$$" stands for
# one real "$". A password written there has to be escaped, and unescaped when
# it is read back from the file.
compose_escape()   { printf '%s' "${1//\$/\$\$}"; }
compose_unescape() { printf '%s' "${1//\$\$/\$}"; }

# container_exists <regex> — true when a container (running or not) has a matching name.
container_exists() {
    command -v docker >/dev/null 2>&1 || return 1
    local names
    names="$(docker ps -a --format '{{.Names}}' 2>/dev/null)" || return 1
    grep -E "$1" <<< "$names" >/dev/null
}
