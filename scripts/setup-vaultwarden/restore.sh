#!/bin/bash
# restore.sh — Restore VaultWarden from a backup archive.
# Data is OVERWRITTEN. The backup archive itself is preserved.
set -euo pipefail

source ~/scripts/.install
source ~/scripts/.backup
source ~/scripts/commons/lib.sh
source ~/scripts/commons/versions.sh
source ~/scripts/setup-vaultwarden/vars.sh

if [ -z "${VW_BACKUP_ZIP_PASSWORD:-}" ]; then
    echo "Error: VW_BACKUP_ZIP_PASSWORD is not set in .backup"
    exit 1
fi

if ! container_exists '^vaultwarden$'; then
    die "VaultWarden is not installed on this server. Install it first, then restore."
fi

# The folder the running container really uses.
DATA_DIR="$(vw_data_dir)"
REMOTE_NAME="VaultWardenBackup"
RCLONE_DIR="${VW_BACKUP_RCLONE_DIR:-/VaultWardenBackup}"

echo "=== Restoring VaultWarden into ${DATA_DIR} ==="

RESTORE_TMPDIR="$(mktemp -d)"
STOPPED=false

cleanup() {
    rm -rf "${RESTORE_TMPDIR}"
    # Whatever happened above, do not leave the vault switched off.
    if [ "$STOPPED" = "true" ]; then
        docker start vaultwarden >/dev/null 2>&1 || true
        docker start vaultwarden-backup >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT

# List all backups and let the user pick one
echo "Fetching available backups from '${REMOTE_NAME}:${RCLONE_DIR}'..."
# Captured first: a storage that cannot be reached must not read as "no backups".
# rclone is started directly (--entrypoint): the image's own entry script
# reports success whatever rclone answered. Archives are named by date, so the
# reverse sort puts the newest first.
BACKUP_LIST="$(docker run --rm --entrypoint rclone \
    --mount type=volume,source=vaultwarden-rclone-data,target=/config/ \
    "$VAULTWARDEN_BACKUP_IMAGE" \
    lsf --files-only "${REMOTE_NAME}:${RCLONE_DIR}" | sort -r)" \
    || die "could not list '${REMOTE_NAME}:${RCLONE_DIR}'. Is the storage reachable? Nothing was changed."
BACKUPS=()
if [ -n "$BACKUP_LIST" ]; then
    mapfile -t BACKUPS <<< "$BACKUP_LIST"
fi

if [ ${#BACKUPS[@]} -eq 0 ]; then
    echo "Error: No backup files found on '${REMOTE_NAME}:${RCLONE_DIR}'."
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
echo "Downloading ${BACKUP_FILENAME}..."
docker run --rm --entrypoint rclone \
    --mount type=volume,source=vaultwarden-rclone-data,target=/config/ \
    --mount type=bind,source="${RESTORE_TMPDIR}",target=/restore/ \
    "$VAULTWARDEN_BACKUP_IMAGE" \
    copy "${REMOTE_NAME}:${RCLONE_DIR}/${BACKUP_FILENAME}" /restore/ \
    || die "could not download ${BACKUP_FILENAME}. Nothing was changed."
[ -s "${RESTORE_TMPDIR}/${BACKUP_FILENAME}" ] \
    || die "${BACKUP_FILENAME} did not arrive from the storage. Nothing was changed."

# Does the password open this archive? Asked before anything is stopped. An
# archive made before VW_BACKUP_ZIP_PASSWORD was changed needs the password of
# its day.
export RESTORE_ZIP_PASSWORD="${VW_BACKUP_ZIP_PASSWORD}"
export RESTORE_ZIP_FILE="${BACKUP_FILENAME}"
opens_archive() {
    docker run --rm \
        --mount type=bind,source="${RESTORE_TMPDIR}",target=/restore/,readonly \
        -e RESTORE_ZIP_PASSWORD -e RESTORE_ZIP_FILE \
        --entrypoint sh \
        "$VAULTWARDEN_BACKUP_IMAGE" \
        -c '7z t -p"$RESTORE_ZIP_PASSWORD" "/restore/$RESTORE_ZIP_FILE"' >/dev/null 2>&1 </dev/null
}
if ! opens_archive; then
    echo "VW_BACKUP_ZIP_PASSWORD from .backup does not open ${BACKUP_FILENAME}."
    echo "Enter the password this archive was made with:"
    read -rs RESTORE_ZIP_PASSWORD
    export RESTORE_ZIP_PASSWORD
    opens_archive || die "that password does not open the archive either. Nothing was changed."
fi
echo "✓ The password opens ${BACKUP_FILENAME}"

# Stop VaultWarden. By container name: that works whichever folder compose.yaml
# was in when the containers were created.
STOPPED=true
docker stop vaultwarden-backup >/dev/null 2>&1 || true
docker stop vaultwarden >/dev/null
echo "✓ Stopped VaultWarden"

# The archive password is handed to the container as an environment variable
# named on the command line (-e NAME), so it does not appear among this
# server's process arguments for the length of the docker command.
docker run --rm \
    --mount type=bind,source="${DATA_DIR}",target=/data/ \
    --mount type=bind,source="${RESTORE_TMPDIR}",target=/bitwarden/restore/ \
    -e DATA_DIR="/data" \
    -e RESTORE_ZIP_PASSWORD -e RESTORE_ZIP_FILE \
    --entrypoint bash \
    "$VAULTWARDEN_BACKUP_IMAGE" \
    -c '. /app/restore.sh; restore --zip-file "$RESTORE_ZIP_FILE" --password "$RESTORE_ZIP_PASSWORD" --force-restore'
rm -f "${DATA_DIR}/db.sqlite3-wal" "${DATA_DIR}/db.sqlite3-shm"
echo "✓ VaultWarden restored"

# Restart
docker start vaultwarden >/dev/null
docker start vaultwarden-backup >/dev/null 2>&1 || true
STOPPED=false
echo "✓ VaultWarden restarted"
