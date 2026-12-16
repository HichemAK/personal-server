#!/bin/bash
# config-cron.sh — (re)write the nightly backup job of Mailcow.
#
# Run by setup.sh during an install, and by start.sh on every later setup: a
# job written by an older version of these scripts called backup.sh directly,
# without the wrapper that records how the backup went.
set -euo pipefail

source ~/scripts/.backup

[ -n "${MC_BACKUP_MOUNT:-}" ] || exit 0

printf 'PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin\n%s root bash /root/scripts/commons/run-backup.sh mailcow /root/scripts/setup-mailcow/backup.sh MC_BACKUP_CHECKIN_URL >> /var/log/mailcow-backup.log 2>&1\n' \
    "${MC_BACKUP_CRON:-0 3 * * *}" \
    | sudo tee /etc/cron.d/mailcow-backup > /dev/null
echo "✓ Mailcow backup cron installed (${MC_BACKUP_CRON:-0 3 * * *})"
