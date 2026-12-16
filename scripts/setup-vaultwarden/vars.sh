#!/bin/bash
# vars.sh — where Vaultwarden's files are. Source this file; do not run it.
# install.sh, restore.sh, remove.sh and config-fail2ban.sh all read the data
# folder from here, so they cannot disagree about it.

# Folder used by a new install.
VW_DEFAULT_DATA_DIR=/data/vw

# vw_data_dir — print the host folder that holds the vault.
#
# The answer comes from the existing container when there is one: earlier
# versions of these scripts used /data/vw, $HOME/vw-data or /data/vw-data
# depending on the day of the install, and the container is the one place
# that says where the data of *this* server really is.
vw_data_dir() {
    local dir=""
    if command -v docker >/dev/null 2>&1; then
        dir="$(docker inspect vaultwarden \
            --format '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Source}}{{end}}{{end}}' 2>/dev/null || true)"
    fi
    if [ -n "$dir" ]; then
        printf '%s' "$dir"
        return 0
    fi
    # No container (never installed, or removed by hand): look for a vault left
    # on disk before falling back to the default.
    while IFS= read -r dir; do
        if [ -e "$dir/db.sqlite3" ]; then
            printf '%s' "$dir"
            return 0
        fi
    done < <(vw_known_data_dirs)
    printf '%s' "$VW_DEFAULT_DATA_DIR"
}

# vw_known_data_dirs — every folder a version of these scripts has kept the
# vault in, one per line. VAULTWARDEN_DATA_DIR was a setting of .install for a
# while; a file that still has it is honoured.
vw_known_data_dirs() {
    if [ -n "${VAULTWARDEN_DATA_DIR:-}" ]; then
        printf '%s\n' "$VAULTWARDEN_DATA_DIR"
    fi
    printf '%s\n' "$VW_DEFAULT_DATA_DIR" /data/vw-data /root/vw-data
}

# SHA-256 of the archive password that .backup.example was published with for
# a while (the hash, so that the password is not repeated here).
VW_PUBLISHED_PASSWORD_SHA256=baf96aca69252a82cb743f6bd1baca9e03617e3946f881ca2973b1b9da381664

# vw_write_credentials — leave the admin token where the end of ./setup.sh
# shows it once and then deletes it.
vw_write_credentials() {
    local file=/root/.credentials-vaultwarden
    ( umask 077
      {
          echo "============ VaultWarden ============"
          echo "  Admin URL   : https://${VAULTWARDEN_FQDN}/admin"
          echo "  Admin token : ${VW_ADMIN_TOKEN}"
      } > "$file" )
    chmod 600 "$file"
}
