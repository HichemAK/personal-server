#!/bin/bash
# backup.sh — Back up Mailcow to the configured mount.
set -euo pipefail

source ~/scripts/.install
source ~/scripts/.backup
source ~/scripts/commons/lib.sh

if [ -z "${MC_BACKUP_MOUNT:-}" ]; then
    echo "Error: MC_BACKUP_MOUNT is not set in .backup"
    exit 1
fi

N="${MC_BACKUP_MOUNT}"
MOUNT_POINT="$(mount_var "$N" POINT)"

if [ -z "${MOUNT_POINT:-}" ]; then
    echo "Error: MOUNT_${N}_POINT is not set in .install"
    exit 1
fi

# Without the drive, mkdir below would create the folder on the server's own
# disk and the backup would "succeed" there. A slot declared as "none" in
# .install is a local folder chosen on purpose: nothing to check.
require_backup_drive "$N" "$MOUNT_POINT"

MAILCOW_BACKUP_LOCATION="${MOUNT_POINT}/${MC_BACKUP_SUBDIR:-backups/mailcow}"
mkdir -p "${MAILCOW_BACKUP_LOCATION}"

echo "=== Backing up Mailcow to ${MAILCOW_BACKUP_LOCATION} ==="

cd /opt/mailcow-dockerized
MAILCOW_BACKUP_LOCATION="${MAILCOW_BACKUP_LOCATION}" \
    ./helper-scripts/backup_and_restore.sh backup all \
    --delete-days "${MC_BACKUP_KEEP_DAYS:-30}"

echo "✓ Mailcow backup complete"
