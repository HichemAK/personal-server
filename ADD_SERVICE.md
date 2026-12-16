# Adding a New Service

This guide explains how to integrate a new self-hosted service into this tool.

**Start by copying an existing setup folder** and adapting it rather than writing from scratch. Use `setup-vaultwarden` as the reference for services that need backup/restore. Remove what you don't need.

---

## Folder structure

```
scripts/setup-myservice/
  start.sh          # Local launcher — required
  setup.sh          # Server-side install — required
  remove.sh         # Server-side uninstall — required
  backup.sh         # Server-side backup — required unless the service stores no data
  restore.sh        # Server-side restore — required unless the service stores no data
  config-nginx.sh   # Nginx reverse proxy config — recommended but optional
```

---

## Required files

### `start.sh` — local launcher

Runs on the **local machine**. It reads `.install`, handles the `install / uninstall / reinstall` action, and SSHes into the server to run `setup.sh` or `remove.sh`.

```bash
#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
source "$SCRIPT_DIR/../.install"
source "$SCRIPT_DIR/commons/local-lib.sh"

# "install" may come from .install. "uninstall" and "reinstall" are only
# accepted from the command line (./setup.sh uninstall myservice).
ACTION="$(resolve_action myservice "${ACTION_MYSERVICE:-}")"

case "$ACTION" in
    uninstall)
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-myservice/remove.sh'
        exit 0
        ;;
    reinstall)
        ssh root@"$SERVER_IP" 'bash ~/scripts/setup-myservice/remove.sh'
        ;;
    install)
        # On its own line: if the question fails, stop, do not install.
        STATE="$(install_state myservice)" || exit 1
        case "$STATE" in
            complete) echo "MyService is already installed. Skipping."; exit 0 ;;
            partial)  echo "MyService was only partly installed: finishing the install." ;;
            absent)   ;;
        esac
        ;;
    *) echo "Error: ACTION_MYSERVICE must be install (or empty)"; exit 1 ;;
esac

ssh -t root@"$SERVER_IP" 'bash ~/scripts/setup-myservice/setup.sh'
```

`install_state` answers `partial` from the first line of `setup.sh` (`mark_started`) and `complete` once it has reached its last line (`mark_installed`, see below). Until then a new `install` runs `setup.sh` again, so **`setup.sh` must be safe to run twice**: do not regenerate a password that existing data already depends on.

Use `ssh -t` (allocate a TTY) if `setup.sh` may wait for user input (e.g. a Ctrl-C prompt). **The script should however aim to automate as best as possible the process.**

---

### `setup.sh` — server-side install

Runs on the **server** via SSH. Sources `.install` and `.backup`. Installs the service, configures Nginx, and ends by writing credentials to a temp file (if any).

```bash
#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.."
cd "$SCRIPT_DIR"

source ~/scripts/.install
source ~/scripts/.backup
source ./commons/lib.sh
source ./commons/versions.sh

# First line of the work: until mark_installed below, the install counts as unfinished.
mark_started myservice

./commons/install-docker.sh
./commons/install-nginx.sh

# ... install service ...

# Write credentials (if any) to a temp file — they will be displayed at the end of setup.sh (local)
CREDS_FILE=/root/.credentials-myservice
{
    echo "=== MyService ==="
    echo "  Admin URL : https://${MYSERVICE_FQDN}/admin"
    echo "  Password  : ${MYSERVICE_PASSWORD}"
} > "${CREDS_FILE}"
chmod 600 "${CREDS_FILE}"

# Last line: from here on, "install" treats the service as installed.
mark_installed myservice
```

**Listen on `127.0.0.1` only.** Publish the service's port as `127.0.0.1:PORT:PORT`, never as `PORT:PORT`, and let Nginx be the only thing that faces the internet. The root `setup.sh` ends with a check (`commons/check-ports.sh`) that fails when anything else listens on a public address.

**Fix the version.** Add the image to `commons/versions.sh` as `tag@digest` and use that variable in `compose.yaml`, in place of `:latest`.

**Credential files** (`/root/.credentials-*`) are collected and displayed once at the end of the root `setup.sh`, then deleted. `/root/` is mode 700 by default; the explicit `chmod 600` adds an extra layer. Do not echo credentials directly to the terminal — write them only to this file.

**Backup.** The backup mechanism is setuped in this file as well if enabled by the user in `.backup` file. The backup implementation is up to you — direct write to a mount point (like Mailcow), rclone (like VaultWarden), or any other approach.

---

### `remove.sh` — server-side uninstall

Runs on the **server**. Must clean up everything the service creates: containers, volumes, data directories, Nginx config, cron jobs. Use `|| true` on every removal command so the script is idempotent.

```bash
#!/bin/bash
set -euo pipefail

source ~/scripts/.install
source ~/scripts/commons/lib.sh

unmark_installed myservice

docker stop myservice 2>/dev/null || true
docker rm myservice 2>/dev/null || true
docker volume rm myservice-data 2>/dev/null || true
rm -rf "${MYSERVICE_DATA_DIR:-}"
rm -f /etc/nginx/conf.d/myservice.conf
rm -f /etc/cron.d/myservice-backup
systemctl reload nginx 2>/dev/null || true

echo "✓ MyService removed"
```

---

### `restore.sh` — server-side restore

This file is required for all services that store persistent data. The implementation is up to you, but it must satisfy the **backup/restore contract** below. See `setup-vaultwarden/restore.sh` for an example

---

## The backup/restore contract

> This is the only requirement on the backup/restore implementation. How you satisfy it is your choice.

Given:
1. The service is **freshly installed** with backup enabled in `.backup`
2. At least one backup exists on the configured remote

Running `restore.sh` must:
- Present the available backups
- Let the user select one
- **Successfully restore the service to the state captured in that backup**

A restore is only successful if the service is fully operational and its data matches the backup after the script exits. If the service needs to be stopped, restarted, or have stale files cleaned up (e.g. WAL files for SQLite), `restore.sh` is responsible for all of that.

---

### `config-nginx.sh`

Source this from `setup.sh` if the service sits behind the shared Nginx reverse proxy which is highly recommended. It should write the Nginx config to `/etc/nginx/conf.d/myservice.conf` and obtain a TLS certificate via certbot. See `setup-vaultwarden/config-nginx.sh` for a reference.

- Request the certificate with `issue_certificate "$MYSERVICE_FQDN"` (from `commons/lib.sh`), not by calling certbot directly: it passes the contact address that certbot needs to run unattended.
- Add `include /etc/nginx/snippets/personal-server-tls.conf;` to the HTTPS `server` block, so every site has the same TLS settings.
- Nginx is reloaded automatically when a certificate is renewed. If the service keeps its own copy of the certificate, add a hook in `/etc/letsencrypt/renewal-hooks/deploy/` (see `setup-mailcow/config-nginx.sh`).

---

## Wiring up to the root `setup.sh`

Add the service's name to the `SERVICES` list at the top of the root `setup.sh`. The name must match the folder (`scripts/setup-<name>/`) and the variable (`ACTION_<NAME>`):

```bash
SERVICES="vaultwarden mailcow nextcloud chhoto omv myservice"
```

---

## Configuration variables

### `.install`

Add an `ACTION_MYSERVICE` variable and any service-specific settings. Follow the existing comment style:

```bash
# =============================================================================
# [MyService]
#
# ACTION_MYSERVICE : install | (empty to skip)     — to remove: ./setup.sh uninstall myservice
# MYSERVICE_FQDN   : fully qualified domain name
# MYSERVICE_DATA_DIR : host path for persistent data
# =============================================================================

ACTION_MYSERVICE=
MYSERVICE_FQDN=my.yourdomain.com
MYSERVICE_DATA_DIR=/data/myservice
```

### `.backup`

Add a section only if the service has backup-related settings. Use a consistent prefix (e.g. `MY_`):

```bash
# =============================================================================
# [MyService]
#
# MY_BACKUP_MOUNT    : mount slot index from .install (empty → backup disabled)
# MY_BACKUP_SUBDIR   : path within the mount for backups
# MY_BACKUP_CRON     : cron schedule
# MY_BACKUP_KEEP_DAYS: retention in days
# =============================================================================

MY_BACKUP_MOUNT=
MY_BACKUP_SUBDIR=backups/myservice
MY_BACKUP_CRON="0 4 * * *"
MY_BACKUP_KEEP_DAYS=30
```

---

## Commons scripts

These scripts live in `scripts/commons/` and are available to all services on the server.

| Script | What it does |
|---|---|
| `lib.sh` | Helpers for server-side scripts — source it: `mark_started`, `mark_installed`, `compose_escape`, `issue_certificate`, `require_mounted`, `mount_var`, `die` |
| `local-lib.sh` | Helpers for `start.sh` (local) — source it: `resolve_action`, `install_state` |
| `versions.sh` | Every pinned third-party version (images as `tag@digest`, `yq`, Nextcloud's compose file) — source it |
| `install-docker.sh` | Installs Docker from Docker's signed apt repository; no-op if already installed |
| `install-yq.sh` | Installs the pinned `yq` for the server's architecture and checks its SHA-256 |
| `install-nginx.sh` | Installs Nginx from the official nginx.org repo + certbot; no-op if already installed. Also writes the shared TLS snippet and the reload-on-renewal hook |
| `install-state.sh` | Prints `complete`, `partial` or `absent` for a service (used by `start.sh` through `install_state`) |
| `run-backup.sh` | Wrapper for backup cron jobs: records the result of the last run and sends the check-in from `.backup` |
| `check-ports.sh` | Lists the TCP ports open to the outside and fails on an unexpected one; run at the end of the root `setup.sh` |
| `setup-mount.sh` | Provides the `mount_drives` function — source this to mount all `MOUNT_N_*` drives defined in `.install` |
| `run-mount.sh` | Thin wrapper that sources `.install` + `setup-mount.sh` and calls `mount_drives` |
| `secure-folder.sh` | Sets `~/scripts/` to `root:root 700/600` with `chmod u+x` on `.sh` files |
| `swap.sh` | Creates a swap file of a given size; no-op if already present |
| `init-server.sh` | Runs locally — remembers the server's SSH key (and stops if it has changed), rsyncs `scripts/`, `.install`, `.backup`, `.security` to the server and runs `apt update` + `secure-folder.sh` + `harden.sh` |
| `toggle-ssh-forwarding.sh` | Enables/disables SSH local port forwarding; used by services that expose a local management UI |
| `port-traffic.sh` | Allows/blocks a port in the firewall |

Call them using relative paths from `$SCRIPT_DIR` (the `scripts/` directory):

```bash
./commons/install-docker.sh
./commons/install-nginx.sh
source ./commons/setup-mount.sh   # only when you need mount_drives directly
```

---

## Checklist

- [ ] `start.sh` handles `install`, `uninstall`, `reinstall` through `resolve_action`; `uninstall` exits after `remove.sh`
- [ ] `setup.sh` sources `.install` (and `.backup` if needed), can be run twice without harm, starts with `mark_started` and ends with `mark_installed`
- [ ] The service's ports are published on `127.0.0.1` only, and its image is pinned in `commons/versions.sh`
- [ ] Credentials are written to `/root/.credentials-myservice` with `chmod 600`, not echoed directly
- [ ] `remove.sh` calls `unmark_installed` and cleans up containers, volumes, data dirs, Nginx config, and cron jobs
- [ ] `restore.sh` exist unless the service stores no persistent data
- [ ] Backup is opt-in via a variable in `.backup`; `setup.sh` installs the cron only when it is set, through `commons/run-backup.sh`
- [ ] A backup that writes to a mounted drive calls `require_mounted` first
- [ ] The backup/restore contract is satisfied: `restore.sh` on a fresh install with existing backups restores successfully
- [ ] `.install` has `ACTION_MYSERVICE` and all service variables documented in a comment block
- [ ] `.backup` has a section with a consistent prefix if the service needs backup config
- [ ] The service's name is in the `SERVICES` list of the root `setup.sh`
