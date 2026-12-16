#!/bin/bash
# local-lib.sh — helpers for the scripts that run on your own machine
# (setup.sh and each service's start.sh). Source this file; do not run it.
# Kept to what bash 3.2 understands, the version macOS ships.

# resolve_action <service> <value of ACTION_<SERVICE> in .install>
#
# Prints the action to run. "install" may come from .install. "uninstall" and
# "reinstall" delete data, so they are only accepted from the command line
# (./setup.sh uninstall <service>), where they are asked for once and confirmed.
# Left in .install, they would run again on every later setup.
resolve_action() {
    local service="$1" action="${2:-}"

    if [ "${PS_SERVICE:-}" = "$service" ] && [ -n "${PS_ACTION:-}" ]; then
        printf '%s' "$PS_ACTION"
        return 0
    fi

    case "$action" in
        uninstall|reinstall)
            echo "Error: '${action}' for ${service} is set in .install, where it would run again on every setup." >&2
            echo "       Set it to 'install' (or leave it empty) and run:  ./setup.sh ${action} ${service}" >&2
            return 1
            ;;
    esac

    printf '%s' "$action"
}

# install_state <service> — complete | partial | absent, as seen on the server.
# Fails (and says why) when the server gives no clear answer: taking silence
# for "absent" would run a full install over a service that is in use.
install_state() {
    local out state
    out="$(ssh root@"$SERVER_IP" "bash ~/scripts/commons/install-state.sh $1")" || {
        echo "Error: could not ask the server how far the install of $1 got." >&2
        return 1
    }
    # Last line only: a login script on the server may print something first.
    state="$(printf '%s\n' "$out" | tail -n 1 | tr -d '\r')"
    case "$state" in
        complete|partial|absent)
            printf '%s' "$state"
            ;;
        *)
            echo "Error: unexpected answer about the install of $1: '${state}'" >&2
            return 1
            ;;
    esac
}
