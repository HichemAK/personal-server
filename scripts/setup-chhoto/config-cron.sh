#!/bin/bash
# config-cron.sh — (re)write the nightly backup job of Chhoto URL.
#
# Run by setup.sh during an install, and by start.sh on every later setup: a
# job written by an older version of these scripts called backup.sh directly,
# without the wrapper that records how the backup went.
set -euo pipefail

source ~/scripts/.backup

[ -n "${CU_BACKUP_MOUNT:-}" ] || exit 0

printf 'PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin\n%s root bash /root/scripts/commons/run-backup.sh chhoto /root/scripts/setup-chhoto/backup.sh CU_BACKUP_CHECKIN_URL >> /var/log/chhoto-backup.log 2>&1\n' \
    "${CU_BACKUP_CRON:-0 1 * * *}" \
    | sudo tee /etc/cron.d/chhoto-backup > /dev/null
echo "✓ Chhoto URL backup cron installed (${CU_BACKUP_CRON:-0 1 * * *})"
