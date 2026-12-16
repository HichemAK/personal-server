#!/bin/bash
# backup.sh — Back up Chhoto URL's SQLite database to the configured mount.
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

# Without the drive, mkdir below would create the folder on the server's own
# disk and the backup would "succeed" there. A slot declared as "none" in
# .install is a local folder chosen on purpose: nothing to check.
require_backup_drive "$N" "$MOUNT_POINT"

BACKUP_DIR="${MOUNT_POINT}/${CU_BACKUP_SUBDIR:-backups/chhoto}"
mkdir -p "${BACKUP_DIR}"

TIMESTAMP=$(date +%Y%m%d_%H%M%S)
OUTFILE="${BACKUP_DIR}/chhoto_${TIMESTAMP}.sqlite.gz.enc"

echo "=== Backing up Chhoto URL to ${BACKUP_DIR} ==="

cd ~/scripts/setup-chhoto

# The key that locks the archive. CU_BACKUP_PASSWORD keeps working when the
# service's own password changes. Without it, the service's sign-in password is
# used, as before: archives then need the password in use on the day they were made.
if [ -n "${CU_BACKUP_PASSWORD:-}" ]; then
    BACKUP_KEY="${CU_BACKUP_PASSWORD}"
else
    BACKUP_KEY="$(compose_unescape "$(yq '.services.chhoto-url.environment.password' ~/scripts/setup-chhoto/compose.yaml)")"
fi
# Read by openssl from the environment: a key given as an argument could be
# seen by every account on the server while the command runs.
export BACKUP_KEY

# Check if the database exists before stopping the container
# Status 1 is the answer "no such file". Anything else means the question
# could not be asked (image not downloadable, volume gone, Docker stopped), and
# that must not pass for "nothing to back up yet".
docker volume inspect chhoto-db >/dev/null 2>&1 \
    || die "the chhoto-db volume was not found. Is Docker running, and is Chhoto URL installed? No backup was made."
DB_CHECK=0
docker run --rm -v chhoto-db:/db:ro "$ALPINE_IMAGE" sh -c 'test -f /db/urls.sqlite' || DB_CHECK=$?
if [ "$DB_CHECK" -eq 1 ]; then
    echo "No database file found (no URLs created yet), skipping backup"
    exit 0
elif [ "$DB_CHECK" -ne 0 ]; then
    die "could not look inside the chhoto-db volume (docker exit status ${DB_CHECK}). No backup was made."
fi

# Whatever happens between the stop and the end of this script (drive gone,
# disk full), start the service again and leave no half-written archive.
finish() {
    rm -f "${OUTFILE}.partial"
    docker compose start chhoto-url
}
trap finish EXIT

# Stop the container to ensure a clean copy with no pending WAL transactions
docker compose stop chhoto-url

docker run --rm \
    -v chhoto-db:/db:ro \
    "$ALPINE_IMAGE" sh -c 'cat /db/urls.sqlite' \
    | gzip \
    | openssl enc -aes-256-cbc -pbkdf2 -pass env:BACKUP_KEY > "${OUTFILE}.partial"
mv "${OUTFILE}.partial" "${OUTFILE}"

# Retention: remove dumps older than CU_BACKUP_KEEP_DAYS
find "${BACKUP_DIR}" -name "chhoto_*.sqlite.gz.enc" -mtime "+${CU_BACKUP_KEEP_DAYS:-30}" -delete

echo "✓ Chhoto URL backup complete: ${OUTFILE}"
