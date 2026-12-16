#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Services, in the order they are installed.
SERVICES="vaultwarden mailcow nextcloud chhoto omv"

usage() {
    cat <<'EOF'
Usage:
  ./setup.sh                        Install every service set to "install" in .install
  ./setup.sh install   <service>    Install one service (or finish a partly installed one)
  ./setup.sh uninstall <service>    Remove one service AND ITS DATA
  ./setup.sh reinstall <service>    Remove one service AND ITS DATA, then install it again

Services: vaultwarden, mailcow, nextcloud, chhoto, omv

Options:
  -y, --yes       Do not ask for confirmation before uninstall / reinstall
  --new-server    Forget the remembered SSH key of SERVER_IP first.
                  Use it once after rebuilding the server, never otherwise.
  -h, --help      Show this help
EOF
}

CLI_ACTION=""
CLI_SERVICE=""
ASSUME_YES=false
export PS_NEW_SERVER=false

while [ $# -gt 0 ]; do
    case "$1" in
        -h|--help) usage; exit 0 ;;
        -y|--yes) ASSUME_YES=true ;;
        --new-server) PS_NEW_SERVER=true ;;
        install|uninstall|reinstall)
            if [ -n "$CLI_ACTION" ]; then
                usage
                exit 1
            fi
            CLI_ACTION="$1"
            ;;
        -*)
            echo "Error: unknown option '$1'"
            echo ""
            usage
            exit 1
            ;;
        *)
            # The one word that is not an option: the service the action is for.
            if [ -z "$CLI_ACTION" ] || [ -n "$CLI_SERVICE" ]; then
                echo "Error: unknown argument '$1'"
                echo ""
                usage
                exit 1
            fi
            CLI_SERVICE="$1"
            ;;
    esac
    shift
done

if [ -n "$CLI_ACTION" ] && [ -z "$CLI_SERVICE" ]; then
    echo "Error: '$CLI_ACTION' needs the name of a service."
    echo ""
    usage
    exit 1
fi

if [ -n "$CLI_SERVICE" ]; then
    case " $SERVICES " in
        *" $CLI_SERVICE "*) ;;
        *) echo "Error: unknown service '$CLI_SERVICE'. Services: $SERVICES"; exit 1 ;;
    esac
fi

# Load configuration
for _file in .install .backup .security; do
    if [ ! -f "$SCRIPT_DIR/$_file" ]; then
        echo "Error: $_file file not found."
        echo "Copy $_file.example to $_file, fill in your values, then run: chmod 600 $_file"
        exit 1
    fi
done
source "$SCRIPT_DIR/.install"
source "$SCRIPT_DIR/.backup"

if [ -z "${SERVER_IP:-}" ]; then
    echo "Error: SERVER_IP is not set in .install"
    exit 1
fi

# action_from_file <service> — the value of ACTION_<SERVICE> in .install
action_from_file() {
    local var
    var="ACTION_$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')"
    printf '%s' "${!var:-}"
}

# --- Checks made before anything is sent to the server ---

# A deletion is something you do once. Written in .install it would be done
# again by every later run, so it is refused there.
for _service in $SERVICES; do
    case "$(action_from_file "$_service")" in
        ""|install) ;;
        uninstall|reinstall)
            echo "Error: ACTION for $_service is '$(action_from_file "$_service")' in .install."
            echo "Removing a service is no longer read from .install, where it would run"
            echo "again on every later setup. Set it to 'install' or leave it empty, then run:"
            echo "    ./setup.sh $(action_from_file "$_service") $_service"
            exit 1
            ;;
        *)
            echo "Error: ACTION for $_service in .install must be 'install' or empty."
            exit 1
            ;;
    esac
done

# will_install <service> — true when this run installs that service
will_install() {
    if [ -n "$CLI_ACTION" ]; then
        [ "$CLI_SERVICE" = "$1" ] && [ "$CLI_ACTION" != "uninstall" ]
    else
        [ "$(action_from_file "$1")" = "install" ]
    fi
}

if will_install vaultwarden && [ -n "${VW_BACKUP_MOUNT:-}" ]; then
    if [ -z "${VW_BACKUP_ZIP_PASSWORD:-}" ]; then
        echo "Error: VW_BACKUP_MOUNT is set in .backup but VW_BACKUP_ZIP_PASSWORD is empty."
        echo "Choose a password (openssl rand -base64 32) and keep a copy outside the server."
        exit 1
    fi
    # .backup.example used to ship with a password already filled in. That value
    # is public, so an archive locked with it is not locked. (Compared by its
    # SHA-256, so that it is not repeated here.)
    _sum="$(printf '%s' "$VW_BACKUP_ZIP_PASSWORD" | { sha256sum 2>/dev/null || shasum -a 256; } | cut -d' ' -f1)"
    if [ "$_sum" = "baf96aca69252a82cb743f6bd1baca9e03617e3946f881ca2973b1b9da381664" ]; then
        echo "Error: VW_BACKUP_ZIP_PASSWORD in .backup is the value that older versions of"
        echo ".backup.example were published with. Anyone can read it. Choose your own"
        echo "(openssl rand -base64 32), then run setup again."
        exit 1
    fi
fi

# --- Removing a service: ask once, here, before anything happens ---
if [ "$CLI_ACTION" = "uninstall" ] || [ "$CLI_ACTION" = "reinstall" ]; then
    echo "================================================================"
    echo "  $CLI_ACTION $CLI_SERVICE on $SERVER_IP"
    echo "  This DELETES $CLI_SERVICE and ALL ITS DATA on the server."
    echo "  Backups already on the remote storage are not touched."
    echo "================================================================"
    if [ "$ASSUME_YES" != "true" ]; then
        # No answer possible (no terminal): that is a "no", said out loud.
        read -r -p "Type the service name ($CLI_SERVICE) to confirm: " _answer || _answer=""
        if [ "$_answer" != "$CLI_SERVICE" ]; then
            echo "Not confirmed. Nothing was changed."
            exit 1
        fi
    fi
fi

echo "====== Server Setup ======"
echo ""

# Sync scripts and config to the remote server
bash "$SCRIPT_DIR/scripts/commons/init-server.sh"

# Mount drives once on the server before any service setup
echo "=== Mounting drives ==="
ssh root@"$SERVER_IP" '~/scripts/commons/run-mount.sh && ~/scripts/commons/swap.sh 4096 /swapfile'

# Run the action given on the command line, or install the services selected in .install
_installed=false

if [ -n "$CLI_ACTION" ]; then
    _installed=true
    PS_SERVICE="$CLI_SERVICE" PS_ACTION="$CLI_ACTION" "$SCRIPT_DIR/scripts/setup-$CLI_SERVICE/start.sh"
else
    for _service in $SERVICES; do
        if [ "$(action_from_file "$_service")" = "install" ]; then
            _installed=true
            "$SCRIPT_DIR/scripts/setup-$_service/start.sh"
        fi
    done
fi

if [ "$_installed" = "false" ]; then
    echo "No services selected."
    echo "Set ACTION_VAULTWARDEN, ACTION_MAILCOW, ACTION_NEXTCLOUD or ACTION_CHHOTO"
    echo "to install in .install, or name one: ./setup.sh install <service>"
fi

# Display and clean up credentials from all installed services
echo ""
ssh root@"$SERVER_IP" '
    found=false
    for f in ~/.credentials-*; do
        [ -f "$f" ] || continue
        found=true
        break
    done
    if [ "$found" = "true" ]; then
        echo "================================================================"
        echo "  SETUP COMPLETE — Save these credentials now."
        echo "  They will not be shown again."
        echo "================================================================"
        for f in ~/.credentials-*; do
            [ -f "$f" ] || continue
            cat "$f"
            echo ""
        done
        echo "================================================================"
        shred -uz -n 6 ~/.credentials-* || true
    fi
    # shred -uz -n 6 ~/scripts/.*

    # How the last nightly backup of each service went (written by commons/run-backup.sh)
    for f in /var/lib/personal-server/backup/*; do
        [ -f "$f" ] || continue
        echo "Last backup of $(basename "$f"): $(cat "$f")"
    done
'

# Last step: what can the outside reach? Fails when a port nobody asked for
# is listening on a public address.
echo ""
if ! ssh root@"$SERVER_IP" 'bash ~/scripts/commons/check-ports.sh'; then
    echo ""
    echo "Setup finished, but the port check above needs your attention."
    exit 1
fi
