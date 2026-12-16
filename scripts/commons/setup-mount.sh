#!/bin/bash
# setup-mount.sh
# Provides the mount_drives function. Source this file, then call mount_drives.
# All mount configuration is read from MOUNT_N_* environment variables
# (already sourced from ~/scripts/.install by the calling script).

source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

# set_fstab_entry <mount point> <line> — make <line> the only /etc/fstab entry
# for that mount point (an entry written by an earlier run is replaced).
set_fstab_entry() {
    local point="$1" entry="$2" tmp
    tmp="$(mktemp)"
    awk -v mp="$point" '/^[[:space:]]*#/ || $2 != mp' /etc/fstab > "$tmp"
    echo "$entry" >> "$tmp"
    sudo tee /etc/fstab < "$tmp" > /dev/null
    rm -f "$tmp"
}

# remove_fstab_entry <mount point>
remove_fstab_entry() {
    local point="$1" tmp
    tmp="$(mktemp)"
    awk -v mp="$point" '/^[[:space:]]*#/ || $2 != mp' /etc/fstab > "$tmp"
    sudo tee /etc/fstab < "$tmp" > /dev/null
    rm -f "$tmp"
}

# unmount_for_remount <type> <mount point> — unmount a drive that is about to
# be mounted again with new settings.
unmount_for_remount() {
    local type="$1" point="$2"
    mountpoint -q "$point" 2>/dev/null || return 0
    echo "⚠  $point is already mounted — unmounting for remount..."
    if [ "$type" = "sftp" ]; then
        fusermount -u "$point" || sudo umount "$point" || sudo umount -l "$point"
    else
        sudo umount "$point" || sudo umount -l "$point"
    fi
}

mount_drives() {
    local n=1

    while true; do
        local type_var="MOUNT_${n}_TYPE"
        local type="${!type_var:-}"

        # Stop iterating when no more slots are defined
        if [ -z "$type" ]; then
            break
        fi

        # Skip explicitly disabled slots
        if [ "$type" = "none" ] || [ "$type" = "skip" ]; then
            echo "Skipping mount slot $n (type=none)"
            n=$((n + 1))
            continue
        fi

        local user_var="MOUNT_${n}_USER"
        local addr_var="MOUNT_${n}_ADDRESS"
        local point_var="MOUNT_${n}_POINT"
        local pass_var="MOUNT_${n}_PASS"
        local port_var="MOUNT_${n}_PORT"

        local MOUNT_USER="${!user_var:-}"
        local MOUNT_ADDRESS="${!addr_var:-}"
        local MOUNT_POINT="${!point_var:-}"
        local MOUNT_PASS="${!pass_var:-}"
        local MOUNT_PORT="${!port_var:-}"

        if [ -z "$MOUNT_POINT" ]; then
            echo "Error: MOUNT_${n}_POINT is not set. Skipping slot $n."
            n=$((n + 1))
            continue
        fi

        echo "=== Mount $n: $type → $MOUNT_POINT ==="

        # These values become fields of a line in /etc/fstab, where a space
        # starts the next field.
        case "${MOUNT_POINT}${MOUNT_ADDRESS}${MOUNT_USER}" in
            *[[:space:]]*) die "MOUNT_${n}_POINT, MOUNT_${n}_ADDRESS and MOUNT_${n}_USER cannot contain spaces." ;;
        esac

        sudo mkdir -p "$MOUNT_POINT"

        case "$type" in
            sftp)
                echo "--- SFTP mount ---"
                local SSH_PORT="${MOUNT_PORT:-22}"
                local remote_path_var="MOUNT_${n}_REMOTE_PATH"
                local REMOTE_PATH="${!remote_path_var:-/home}"
                local copy_key_var="MOUNT_${n}_COPY_SSH_KEY"
                local COPY_KEY="${!copy_key_var:-true}"
                local KEY_FILE=/root/.ssh/id_ed25519
                local SFTP_TARGET="${MOUNT_USER}@${MOUNT_ADDRESS}"
                case "$REMOTE_PATH" in
                    *[[:space:]]*) die "MOUNT_${n}_REMOTE_PATH cannot contain spaces." ;;
                esac

                sudo apt-get install -y sshfs

                # The storage's key is remembered at first contact (in root's
                # known_hosts) and checked on every later connection. Compare the
                # fingerprint printed here with the one your provider publishes.
                local SSH_OPTS="port=${SSH_PORT},StrictHostKeyChecking=accept-new,reconnect,ServerAliveInterval=15,ServerAliveCountMax=3,allow_other,default_permissions"

                # key_works: can root open an SFTP session with its key, no password?
                key_works() {
                    echo "pwd" | sftp -q -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
                        -i "$KEY_FILE" -P "$SSH_PORT" "$SFTP_TARGET" >/dev/null 2>&1
                }

                local USE_KEY=false
                if [ "$COPY_KEY" = "true" ]; then
                    echo "--- Registering the server's SSH key on the storage ---"
                    if [ ! -f "$KEY_FILE" ]; then
                        ssh-keygen -t ed25519 -N "" -f "$KEY_FILE"
                        echo "✓ Generated new SSH keypair at $KEY_FILE"
                    fi
                    if key_works; then
                        USE_KEY=true
                    else
                        sudo apt-get install -y sshpass
                        # The password goes through the environment (sshpass -e),
                        # not the command line, where every account could read it.
                        SSHPASS="$MOUNT_PASS" sshpass -e ssh-copy-id \
                            -i "${KEY_FILE}.pub" \
                            -p "$SSH_PORT" \
                            -s \
                            -o StrictHostKeyChecking=accept-new \
                            "$SFTP_TARGET" || true
                        if key_works; then
                            USE_KEY=true
                        fi
                    fi
                fi

                if [ "$USE_KEY" = "true" ]; then
                    echo "✓ Key access works for ${SFTP_TARGET}:${SSH_PORT}"
                    # Mounted through /etc/fstab, with the key: the line that
                    # works now is the line that runs again after a reboot.
                    local FSTAB_LINE="${SFTP_TARGET}:${REMOTE_PATH} ${MOUNT_POINT} fuse.sshfs ${SSH_OPTS},IdentityFile=${KEY_FILE},_netdev 0 0"
                    if mountpoint -q "$MOUNT_POINT" 2>/dev/null && grep -qxF -- "$FSTAB_LINE" /etc/fstab; then
                        # Nothing changed: a drive in use (a backup running, a
                        # Nextcloud data folder) is not pulled away and back.
                        echo "✓ Already mounted from /etc/fstab with these settings: left as it is"
                    else
                        unmount_for_remount sftp "$MOUNT_POINT"
                        set_fstab_entry "$MOUNT_POINT" "$FSTAB_LINE"
                        echo "✓ Added to /etc/fstab"
                        sudo mount "$MOUNT_POINT"
                    fi
                else
                    # A password cannot be typed at boot, so there is no /etc/fstab
                    # line to write: "password_stdin" there would wait for input
                    # that never comes.
                    unmount_for_remount sftp "$MOUNT_POINT"
                    remove_fstab_entry "$MOUNT_POINT"
                    echo "$MOUNT_PASS" | sudo sshfs \
                        "${SFTP_TARGET}:${REMOTE_PATH}" "$MOUNT_POINT" \
                        -o "${SSH_OPTS},password_stdin"
                    echo "⚠  Mounted with the password: this drive will NOT come back by itself after a reboot."
                    echo "   Run setup again after a reboot, or let the key be registered"
                    echo "   (MOUNT_${n}_COPY_SSH_KEY=true, the default) so it is mounted at boot."
                fi
                echo "✓ SFTP mounted at $MOUNT_POINT (port $SSH_PORT)"
                echo "  Storage key remembered by this server:"
                ssh-keygen -l -F "$( [ "$SSH_PORT" = "22" ] && echo "$MOUNT_ADDRESS" || echo "[${MOUNT_ADDRESS}]:${SSH_PORT}" )" \
                    -f /root/.ssh/known_hosts 2>/dev/null | grep -v '^#' | sed 's/^/    /' || true
                ;;

            smb)
                echo "--- SMB mount ---"
                sudo apt-get install -y cifs-utils

                local share_var="MOUNT_${n}_SHARE"
                local SMB_SHARE="${!share_var:-backup}"
                case "$SMB_SHARE" in
                    *[[:space:]]*) die "MOUNT_${n}_SHARE cannot contain spaces." ;;
                esac

                unmount_for_remount smb "$MOUNT_POINT"

                local CRED_FILE="/etc/samba/credentials_mount${n}"
                sudo mkdir -p /etc/samba
                # Created empty and private first, so that the password is never
                # in a file others can read, even for a moment.
                sudo install -m 600 /dev/null "$CRED_FILE"
                sudo tee "$CRED_FILE" > /dev/null <<EOF
username=$MOUNT_USER
password=$MOUNT_PASS
EOF
                sudo chmod 600 "$CRED_FILE"
                echo "✓ Credentials stored at $CRED_FILE"

                set_fstab_entry "$MOUNT_POINT" \
                    "//${MOUNT_ADDRESS}/${SMB_SHARE} ${MOUNT_POINT} cifs credentials=${CRED_FILE},_netdev 0 0"
                echo "✓ Added to /etc/fstab"

                sudo mount "$MOUNT_POINT"
                echo "✓ SMB mounted at $MOUNT_POINT"
                ;;

            webdav)
                echo "--- WebDAV mount ---"
                sudo apt-get install -y davfs2

                # MOUNT_N_ADDRESS may be a bare host name or a full URL.
                local WEBDAV_URL="$MOUNT_ADDRESS"
                case "$WEBDAV_URL" in
                    http://*|https://*) ;;
                    *) WEBDAV_URL="https://${WEBDAV_URL}" ;;
                esac
                local DAVFS_SECRETS="/etc/davfs2/secrets"

                unmount_for_remount webdav "$MOUNT_POINT"

                # One line per URL, rewritten on every run, so that a password
                # changed in .install replaces the old one. The password is
                # written the way davfs2 reads it: in double quotes, with \ and "
                # escaped.
                local DAV_PASS="${MOUNT_PASS//\\/\\\\}"
                DAV_PASS="${DAV_PASS//\"/\\\"}"
                local secrets_tmp
                secrets_tmp="$(mktemp)"
                if sudo test -f "$DAVFS_SECRETS"; then
                    sudo awk -v url="$WEBDAV_URL" '$1 != url' "$DAVFS_SECRETS" > "$secrets_tmp"
                fi
                printf '%s %s "%s"\n' "$WEBDAV_URL" "$MOUNT_USER" "$DAV_PASS" >> "$secrets_tmp"
                sudo install -m 600 -o root -g root "$secrets_tmp" "$DAVFS_SECRETS"
                rm -f "$secrets_tmp"
                echo "✓ WebDAV credentials stored"

                set_fstab_entry "$MOUNT_POINT" \
                    "${WEBDAV_URL} ${MOUNT_POINT} davfs _netdev,auto 0 0"
                echo "✓ Added to /etc/fstab"

                sudo mount "$MOUNT_POINT"
                echo "✓ WebDAV mounted at $MOUNT_POINT"
                ;;

            *)
                echo "Error: Unknown mount type '$type' for slot $n. Valid types: sftp, smb, webdav, none."
                exit 1
                ;;
        esac

        n=$((n + 1))
    done

    sudo systemctl daemon-reload
    echo "✓ All mounts configured"
}
