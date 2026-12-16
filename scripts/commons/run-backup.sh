#!/bin/bash
# run-backup.sh <name> <backup script> [NAME_OF_CHECKIN_URL_VARIABLE]
#
# Runs one backup script for cron, and makes the result visible:
#   - the outcome of the last run is kept in /var/lib/personal-server/backup/<name>
#     (setup.sh prints these files at the end of every run);
#   - after a success, the check-in URL from .backup is fetched, if one is set.
#     A monitor such as healthchecks.io then alerts you when the check-ins stop,
#     which also covers a server that is switched off or a cron that never runs.
set -uo pipefail

NAME="${1:-}"
SCRIPT="${2:-}"
URL_VAR="${3:-}"

if [ -z "$NAME" ] || [ -z "$SCRIPT" ]; then
    echo "Usage: $0 <name> <backup script> [NAME_OF_CHECKIN_URL_VARIABLE]" >&2
    exit 1
fi

source ~/scripts/.backup
source ~/scripts/commons/lib.sh

now() { date -u +%Y-%m-%dT%H:%M:%SZ; }

mkdir -p "$PS_STATE_DIR/backup"
echo "===== $(now) ${NAME}: backup starting ====="

bash "$SCRIPT"
STATUS=$?

if [ "$STATUS" -eq 0 ]; then
    echo "$(now) ok" > "$PS_STATE_DIR/backup/${NAME}"
    echo "===== $(now) ${NAME}: backup ok ====="
    CHECKIN_URL=""
    if [ -n "$URL_VAR" ]; then
        CHECKIN_URL="${!URL_VAR:-}"
    fi
    if [ -n "$CHECKIN_URL" ]; then
        curl -fsS -m 10 --retry 3 -o /dev/null "$CHECKIN_URL" \
            || echo "Warning: the check-in for ${NAME} could not be sent." >&2
    fi
else
    echo "$(now) FAILED (exit ${STATUS}) — see /var/log/${NAME}-backup.log" > "$PS_STATE_DIR/backup/${NAME}"
    echo "===== $(now) ${NAME}: backup FAILED (exit ${STATUS}) ====="
fi

exit "$STATUS"
