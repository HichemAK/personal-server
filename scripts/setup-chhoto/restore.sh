#!/bin/bash
# restore.sh — Restore Chhoto URL's SQLite database from a backup.
# Data is OVERWRITTEN. The backup file itself is preserved.
set -euo pipefail

source ~/scripts/.install
source ~/scripts/.backup
source ~/scripts/commons/lib.sh
source ~/scripts/commons/versions.sh

if [ -z "${CU_BACKUP_MOUNT:-}" ]; then
    echo "Error: CU_BACKUP_MOUNT is not set in .backup"
    exit 1
fi

N="${CU_BACKUP_MOUNT}"
MOUNT_POINT="$(mount_var "$N" POINT)"

if [ -z "${MOUNT_POINT:-}" ]; then
    echo "Error: MOUNT_${N}_POINT is not set in .install"
    exit 1
fi

require_backup_drive "$N" "$MOUNT_POINT"

BACKUP_DIR="${MOUNT_POINT}/${CU_BACKUP_SUBDIR:-backups/chhoto}"

echo "=== Restoring Chhoto URL ==="

# List available backups, newest first
mapfile -t BACKUPS < <(ls -t "${BACKUP_DIR}"/chhoto_*.sqlite.gz.enc 2>/dev/null | xargs -I{} basename {})

if [ ${#BACKUPS[@]} -eq 0 ]; then
    echo "Error: No backup files found in ${BACKUP_DIR}."
    exit 1
fi

echo ""
for i in "${!BACKUPS[@]}"; do
    echo "  [$((i+1))] ${BACKUPS[$i]}"
done
echo ""
echo "Select a backup to restore [1-${#BACKUPS[@]}]:"
read -r SELECTION

if ! [[ "$SELECTION" =~ ^[0-9]+$ ]] || [ "$SELECTION" -lt 1 ] || [ "$SELECTION" -gt "${#BACKUPS[@]}" ]; then
    echo "Invalid selection. Aborted."
    exit 1
fi

BACKUP_FILENAME="${BACKUPS[$((SELECTION-1))]}"

# can_decrypt: does $DECRYPT_KEY open the chosen archive?
# The key is read by openssl from the environment, never given as an argument.
can_decrypt() {
    openssl enc -d -aes-256-cbc -pbkdf2 -pass env:DECRYPT_KEY \
        -in "${BACKUP_DIR}/${BACKUP_FILENAME}" 2>/dev/null | gunzip > /dev/null 2>&1
}

# Try the backup key from .backup first. Archives made before that setting
# existed are locked with the service's sign-in password of the time: ask for it.
export DECRYPT_KEY="${CU_BACKUP_PASSWORD:-}"
ASKED_FOR_PASSWORD=false
if [ -z "$DECRYPT_KEY" ] || ! can_decrypt; then
    echo ""
    if [ -n "$DECRYPT_KEY" ]; then
        echo "CU_BACKUP_PASSWORD does not open this archive: it was probably made before that setting existed."
    fi
    echo -n "Enter the Chhoto URL password (used to access the service online) to decrypt the backup: "
    read -rs DECRYPT_KEY
    echo ""
    ASKED_FOR_PASSWORD=true
fi

# Verify the key decrypts correctly before touching the running container
if ! can_decrypt; then
    echo "Error: Decryption failed. Wrong password or corrupted backup."
    exit 1
fi

echo "Restoring from ${BACKUP_FILENAME}..."

cd ~/scripts/setup-chhoto

# Whatever happens after the stop, bring the service back.
trap 'docker compose up -d' EXIT
docker compose stop chhoto-url
echo "✓ Stopped Chhoto URL"

# Overwrite the SQLite file inside the named volume
openssl enc -d -aes-256-cbc -pbkdf2 -pass env:DECRYPT_KEY \
        -in "${BACKUP_DIR}/${BACKUP_FILENAME}" \
    | gunzip \
    | docker run --rm -i \
        -v chhoto-db:/db \
        "$ALPINE_IMAGE" sh -c 'cat > /db/urls.sqlite'
echo "✓ Database restored"

# Remove WAL files to prevent stale transactions being replayed on startup
docker run --rm \
    -v chhoto-db:/db \
    "$ALPINE_IMAGE" sh -c 'rm -f /db/urls.sqlite-wal /db/urls.sqlite-shm'

# An archive locked with an old sign-in password: make that password the
# service's password again, as this script always did, so that the next
# backups stay readable with the password you just typed.
if [ "$ASKED_FOR_PASSWORD" = "true" ] && [ -z "${CU_BACKUP_PASSWORD:-}" ]; then
    DECRYPT_KEY_COMPOSE="$(compose_escape "$DECRYPT_KEY")" \
        yq -i '.services.chhoto-url.environment.password = strenv(DECRYPT_KEY_COMPOSE)' \
        ~/scripts/setup-chhoto/compose.yaml
    echo "✓ Password updated in compose.yaml"
fi

trap - EXIT
docker compose up -d
echo "✓ Chhoto URL restarted"
