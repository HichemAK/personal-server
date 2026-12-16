#!/bin/bash
# check-ports.sh — list the TCP ports that answer on a public address and
# compare them with the ports that are meant to be open.
#
# Every service here is meant to listen on 127.0.0.1, behind Nginx. One compose
# file with "8080:8080" in place of "127.0.0.1:8080:8080" puts an admin page on
# the internet, and a firewall on the server would not catch it: Docker's
# published ports are routed before ufw's rules are read. So look at what is
# really listening, after every run.
#
# Exit status: 0 when nothing unexpected listens, 1 otherwise. UDP ports are
# listed for information and do not change the result.
set -euo pipefail

if [ -f ~/scripts/.security ]; then
    source ~/scripts/.security
fi
source ~/scripts/commons/lib.sh

ALLOWED="${ALLOWED_PUBLIC_PORTS:-22 80 443}"

# The port(s) sshd really listens on, in case it is not 22.
SSH_PORTS="$(sshd -T 2>/dev/null | awk '$1 == "port" { print $2 }' | xargs || true)"
ALLOWED="$ALLOWED $SSH_PORTS"

# Mailcow serves mail directly: SMTP, submission, IMAP, POP3, Sieve.
if [ -d /opt/mailcow-dockerized ]; then
    ALLOWED="$ALLOWED 25 465 587 110 995 143 993 4190"
fi

# Nextcloud Talk, when enabled in the AIO interface.
if container_exists '^nextcloud-aio-talk$'; then
    ALLOWED="$ALLOWED 3478"
fi

# public_ports — read `ss` lines, print the ports bound to a non-loopback address.
# Local-Address:Port is the 4th column.
public_ports() {
    awk '{ print $4 }' \
        | { grep -vE '^(127\.|\[::1\]|\[::ffff:127\.)' || true; } \
        | sed -E 's/.*:([0-9]+)$/\1/'
}

LISTENING="$(ss -H -tln | public_ports)"

# Ports published by Docker, asked from Docker itself: when its userland proxy
# is switched off, a published port has no listening socket for ss to show.
# (Of a published range, the first port is reported.)
PUBLISHED=""
if command -v docker >/dev/null 2>&1; then
    PUBLISHED="$(docker ps --format '{{.Ports}}' 2>/dev/null | tr ',' '\n' \
        | sed -nE 's/^ *(0\.0\.0\.0|\[::\]|::):([0-9]+)(-[0-9]+)?->[^ ]*\/tcp$/\2/p' || true)"
fi

OPEN="$(printf '%s\n%s\n' "$LISTENING" "$PUBLISHED" | { grep -E '^[0-9]+$' || true; } | sort -un | xargs)"

UDP_OPEN="$(ss -H -uln | public_ports | { grep -E '^[0-9]+$' || true; } | sort -un | xargs)"
udp_note() {
    if [ -n "$UDP_OPEN" ]; then
        echo "  UDP ports bound to a public address (listed, not judged): $UDP_OPEN"
    fi
}

UNEXPECTED=""
for port in $OPEN; do
    case " $ALLOWED " in
        *" $port "*) ;;
        *) UNEXPECTED="$UNEXPECTED $port" ;;
    esac
done

if [ -z "$UNEXPECTED" ]; then
    echo "✓ TCP ports reachable from outside: ${OPEN:-none} (all expected)"
    udp_note
    exit 0
fi

echo "================================================================"
echo "  WARNING: unexpected TCP ports are listening on a public address:"
for port in $UNEXPECTED; do
    owner="$(ss -H -tlnp "sport = :$port" | awk '{ print $NF }' | sort -u | xargs)"
    echo "    port $port  ←  ${owner:-published by a Docker container (docker ps)}"
done
echo ""
echo "  If one of them is meant to be public, add it to ALLOWED_PUBLIC_PORTS"
echo "  in .security. If not, bind that service to 127.0.0.1 and put it"
echo "  behind Nginx."
udp_note
echo "================================================================"
exit 1
