#!/bin/bash
# install-state.sh <service> — print how far the install of a service got:
#   complete   its setup.sh ran to the end
#   partial    something of it exists, but setup.sh never reached its last line
#   absent     nothing of it is on this server
# start.sh uses the answer: "install" skips a complete service, finishes a
# partial one, and installs an absent one.
set -euo pipefail

source ~/scripts/commons/lib.sh

SERVICE="${1:-}"
[ -n "$SERVICE" ] || die "usage: install-state.sh <service>"

if [ -f "$PS_STATE_DIR/installed/$SERVICE" ]; then
    echo complete
    exit 0
fi

# Started by these scripts and never finished: whatever is on the server, the
# last steps of setup.sh may be missing.
if [ -f "$PS_STATE_DIR/started/$SERVICE" ]; then
    echo partial
    exit 0
fi

# No mark at all: the install was made by a version of these scripts that did
# not write marks yet. Tell a finished one from an unfinished one by what the
# last steps of the old install left behind.
started=false
finished=false
case "$SERVICE" in
    vaultwarden)
        if container_exists '^vaultwarden$'; then started=true; fi
        if [ -f /etc/nginx/conf.d/vaultwarden.conf ]; then finished=true; fi
        ;;
    chhoto)
        if container_exists '^chhoto-url$'; then started=true; fi
        if [ -f /etc/nginx/conf.d/chhoto.conf ]; then finished=true; fi
        ;;
    mailcow)
        if [ -d /opt/mailcow-dockerized ]; then started=true; fi
        # Older versions wrote the site under sites-available/.
        if [ -f /etc/nginx/conf.d/mailcow.conf ] \
            || ls /etc/nginx/sites-available/mailcow* >/dev/null 2>&1; then finished=true; fi
        ;;
    nextcloud)
        if container_exists '^nextcloud-aio'; then started=true; fi
        # This container only exists once the AIO web setup has been completed.
        if container_exists '^nextcloud-aio-nextcloud$'; then finished=true; fi
        ;;
    omv)
        if dpkg -s openmediavault >/dev/null 2>&1; then started=true; finished=true; fi
        ;;
    *)
        # A service added later: it has a mark or it is not installed.
        ;;
esac

if [ "$started" = "true" ] && [ "$finished" = "true" ]; then
    mark_installed "$SERVICE"
    echo complete
elif [ "$started" = "true" ]; then
    echo partial
else
    echo absent
fi
