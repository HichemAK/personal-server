#!/bin/bash
# config-backup.sh — Configure the rclone remote for VaultWarden backup
# using the MOUNT_N_* credentials already defined in .install.
set -euo pipefail

source ~/scripts/.install
source ~/scripts/.backup
source ~/scripts/commons/lib.sh
source ~/scripts/commons/versions.sh

if [ -z "${VW_BACKUP_MOUNT:-}" ]; then
    echo "VW_BACKUP_MOUNT is not set in .backup — skipping backup configuration."
    exit 0
fi

if [ -z "${VW_BACKUP_ZIP_PASSWORD:-}" ]; then
    echo "Error: VW_BACKUP_ZIP_PASSWORD is not set in .backup"
    exit 1
fi

N="${VW_BACKUP_MOUNT}"
REMOTE_NAME="VaultWardenBackup"
RCLONE_VOLUME="vaultwarden-rclone-data"

# Read mount variables dynamically
MOUNT_TYPE="$(mount_var "$N" TYPE)"
MOUNT_USER="$(mount_var "$N" USER)"
MOUNT_ADDRESS="$(mount_var "$N" ADDRESS)"
MOUNT_PASS="$(mount_var "$N" PASS)"
MOUNT_PORT="$(mount_var "$N" PORT)"
MOUNT_PORT="${MOUNT_PORT:-22}"
MOUNT_SHARE="$(mount_var "$N" SHARE)"
MOUNT_SHARE="${MOUNT_SHARE:-backup}"

if [ -z "$MOUNT_TYPE" ] || [ "$MOUNT_TYPE" = "none" ]; then
    echo "Error: MOUNT_${N}_TYPE is '${MOUNT_TYPE:-unset}' — cannot use as backup remote."
    exit 1
fi

if [ -z "$MOUNT_USER" ] || [ -z "$MOUNT_ADDRESS" ] || [ -z "$MOUNT_PASS" ]; then
    echo "Error: MOUNT_${N}_USER, MOUNT_${N}_ADDRESS and MOUNT_${N}_PASS must all be set in .install."
    exit 1
fi

echo "=== Configuring rclone remote '${REMOTE_NAME}' from mount ${N} (${MOUNT_TYPE}) ==="

docker volume create "$RCLONE_VOLUME" >/dev/null

# in_backup_image <shell script> — run a script inside the backup image with the
# rclone volume attached. Values are handed over as environment variables named
# on the docker command line (-e NAME), never as arguments: arguments can be
# read by every account on the server while the command runs.
in_backup_image() {
    docker run --rm --entrypoint sh \
        -e REMOTE_NAME -e MOUNT_USER -e MOUNT_ADDRESS -e MOUNT_PASS -e MOUNT_PORT -e MOUNT_SHARE -e REMOTE_URL \
        -e KNOWN_HOSTS -e HOST_KEY_ALGORITHMS \
        --mount type=volume,source="$RCLONE_VOLUME",target=/config/ \
        "$VAULTWARDEN_BACKUP_IMAGE" -c "$1"
}

export REMOTE_NAME MOUNT_USER MOUNT_ADDRESS MOUNT_PASS MOUNT_PORT MOUNT_SHARE
export REMOTE_URL="" KNOWN_HOSTS="" HOST_KEY_ALGORITHMS=""

case "${MOUNT_TYPE}" in
    sftp)
        # rclone checks the storage's identity only when it is given a
        # known_hosts file; without one it accepts any server that answers.
        # Reuse the key this server already remembers for the storage (saved
        # when the drive was mounted); ask the storage only if there is none.
        if [ "$MOUNT_PORT" = "22" ]; then HOST_SPEC="$MOUNT_ADDRESS"; else HOST_SPEC="[${MOUNT_ADDRESS}]:${MOUNT_PORT}"; fi
        KNOWN_HOSTS="$(ssh-keygen -F "$HOST_SPEC" -f /root/.ssh/known_hosts 2>/dev/null \
            | awk -v host="$HOST_SPEC" '!/^#/ && NF >= 3 { print host, $(NF-1), $NF }' || true)"
        if [ -z "$KNOWN_HOSTS" ]; then
            echo "No remembered key for ${HOST_SPEC}: asking the storage for it (trusted on first use)."
            KNOWN_HOSTS="$(ssh-keyscan -p "$MOUNT_PORT" "$MOUNT_ADDRESS" 2>/dev/null | grep -v '^#' || true)"
            if [ -n "$KNOWN_HOSTS" ]; then
                echo "Storage key now trusted for the backups (compare it with the one your provider publishes):"
                ssh-keygen -l -f /dev/stdin <<< "$KNOWN_HOSTS" 2>/dev/null | sed 's/^/    /' || true
            fi
        fi
        [ -n "$KNOWN_HOSTS" ] || die "could not read the SSH key of ${MOUNT_ADDRESS}:${MOUNT_PORT}"

        # Ask the storage for a key of a kind we hold. Otherwise rclone may be
        # offered another of the storage's keys (it prefers ECDSA, OpenSSH
        # prefers Ed25519), find no match for it, and refuse to connect.
        while read -r _ KEY_TYPE _; do
            case "$KEY_TYPE" in
                ssh-rsa) HOST_KEY_ALGORITHMS="$HOST_KEY_ALGORITHMS rsa-sha2-512 rsa-sha2-256 ssh-rsa" ;;
                ?*)      HOST_KEY_ALGORITHMS="$HOST_KEY_ALGORITHMS $KEY_TYPE" ;;
            esac
        done <<< "$KNOWN_HOSTS"
        HOST_KEY_ALGORITHMS="${HOST_KEY_ALGORITHMS# }"

        in_backup_image '
            set -eu
            mkdir -p /config/rclone
            printf "%s\n" "$KNOWN_HOSTS" > /config/rclone/known_hosts
            pass="$(printf "%s" "$MOUNT_PASS" | rclone obscure -)"
            umask 077
            cat > /config/rclone/rclone.conf <<CONF
[$REMOTE_NAME]
type = sftp
host = $MOUNT_ADDRESS
user = $MOUNT_USER
port = $MOUNT_PORT
pass = $pass
known_hosts_file = /config/rclone/known_hosts
host_key_algorithms = $HOST_KEY_ALGORITHMS
CONF
        '
        ;;
    smb)
        # For rclone the first folder of an SMB path is the share. The backup
        # path (VW_BACKUP_RCLONE_DIR) is meant inside the share that is mounted
        # (MOUNT_N_SHARE), so the remote the backups use is an alias that
        # starts there.
        in_backup_image '
            set -eu
            mkdir -p /config/rclone
            pass="$(printf "%s" "$MOUNT_PASS" | rclone obscure -)"
            umask 077
            cat > /config/rclone/rclone.conf <<CONF
[$REMOTE_NAME-server]
type = smb
host = $MOUNT_ADDRESS
user = $MOUNT_USER
pass = $pass

[$REMOTE_NAME]
type = alias
remote = $REMOTE_NAME-server:$MOUNT_SHARE
CONF
        '
        ;;
    webdav)
        # Same rule as the mount itself: a bare host name means https://
        case "$MOUNT_ADDRESS" in
            http://*|https://*) REMOTE_URL="$MOUNT_ADDRESS" ;;
            *) REMOTE_URL="https://${MOUNT_ADDRESS}" ;;
        esac
        in_backup_image '
            set -eu
            mkdir -p /config/rclone
            pass="$(printf "%s" "$MOUNT_PASS" | rclone obscure -)"
            umask 077
            cat > /config/rclone/rclone.conf <<CONF
[$REMOTE_NAME]
type = webdav
url = $REMOTE_URL
vendor = other
user = $MOUNT_USER
pass = $pass
CONF
        '
        ;;
    *)
        echo "Error: mount type '${MOUNT_TYPE}' is not supported for rclone (supported: sftp, smb, webdav)."
        exit 1
        ;;
esac

# Prove the remote answers before the nightly job depends on it.
if in_backup_image 'rclone lsd "$REMOTE_NAME:" >/dev/null'; then
    echo "✓ rclone remote '${REMOTE_NAME}' configured from mount ${N} and reachable"
else
    die "the rclone remote '${REMOTE_NAME}' was written but does not answer. Check MOUNT_${N}_* in .install."
fi
