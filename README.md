# Personal Server Setup

Deploy self-hosted services over SSH from your local machine with a single command.

## Services

| Service | Description |
|---|---|
| [VaultWarden](https://github.com/dani-garcia/vaultwarden) | Unofficial Bitwarden-compatible password manager server |
| [Mailcow](https://github.com/mailcow/mailcow-dockerized) | Full-featured mail server suite (SMTP, IMAP, webmail, spam filtering) |
| [Nextcloud AIO](https://github.com/nextcloud/all-in-one) | Self-hosted cloud storage and collaboration platform |
| [Chhoto URL](https://github.com/SinTan1729/chhoto-url) | Minimal self-hosted URL shortener |

## Prerequisites

- A Debian-based VM (Debian 12 or 13; `amd64` or `arm64`) accessible as `root` over SSH **with a key**, without a password prompt. The root password is only needed afterwards, to sign in to Cockpit.
- Local commands: `ssh`, `rsync`
- DNS records pointing each service's domain to the server — refer to the official documentation of each service for the required records
- Recommended: your provider's firewall in front of the server, allowing only TCP 22, 80 and 443 (plus the mail ports if you install Mailcow). See [Open ports](#open-ports).

## Quick Start
0. Remove `*.example` extension from dot files (`.install`, `.backup`, `.security`).
1. Fill in `.install` with your server IP, domains, and the services to install. All options are documented inside the file.
2. Fill in `.backup` with your backup schedule and remote storage credentials. All options are documented inside the file. Passwords are left empty on purpose: choose your own (`openssl rand -base64 32`) and keep a copy outside the server.
3. Run the setup:
```bash
./setup.sh
```

Credentials for installed services are displayed once at the end of the run. Save them — they will not be shown again.

The first run remembers the server's SSH key; later runs stop if that key has changed. After rebuilding the server (and only then), run `./setup.sh --new-server` once.

## Actions

Installing is a setting. Each service has an `ACTION_<SERVICE>` variable in `.install`:

| Value | Effect |
|---|---|
| `install` | Install the service. Already installed: nothing happens. Installed halfway (an earlier run stopped on an error): the install is finished, existing data is kept. |
| *(empty)* | Skip this service |

Removing is a command, given once:

```bash
./setup.sh uninstall vaultwarden   # remove the service and all its data
./setup.sh reinstall vaultwarden   # remove everything (including data), then install again
./setup.sh install   chhoto        # install one service, whatever .install says
```

> ⚠️ **`uninstall` and `reinstall` permanently delete all service data.** You are asked to type the service's name to confirm (`--yes` skips the question). Backups already on the remote storage are not touched.

`uninstall` and `reinstall` are refused as values in `.install`: left there, they would be carried out again by every later run.

## Backup & Restore

> ⚠️ **Backup is strongly recommended.** If the server is lost or data is corrupted, data that has not been backed up cannot be recovered.

Backup requires a remote storage accessible over **SFTP** (recommended), WebDAV, or SMB. Configure the connection credentials under `MOUNT_N_*` in `.install`, then set the mount index in `.backup` to enable backup for each service.

Backup settings are configured in `.backup` — schedule, remote path, and retention period. All options are documented inside the file.

Things to know:

- **An SFTP drive is mounted with an SSH key**, which the setup registers on the storage. That is what brings the drive back after a reboot.
- **A backup refuses to run when its drive is not mounted**, instead of quietly writing to the server's own disk.
- **Know when backups stop.** The result of each service's last backup is printed at the end of every `./setup.sh`. For a real alert, set the `*_BACKUP_CHECKIN_URL` values in `.backup` (see the file): a monitor such as healthchecks.io then tells you when a backup has not reported in.
- **Changing a backup setting** (password, schedule, folder) in `.backup` takes effect at the next `./setup.sh`, also for a service that is already installed. VaultWarden archives made before a password change still open only with the old password: `restore.sh` asks for it.
- **What is encrypted:** VaultWarden archives (with `VW_BACKUP_ZIP_PASSWORD`) and Chhoto URL dumps (with `CU_BACKUP_PASSWORD`). Mailcow archives are written by Mailcow's own helper and are **not** encrypted by this tool.
- **Try a restore once**, on a spare server, before you rely on any of this.

### Restoring a service

> A fresh install of the service is recommended before restoring. The service must be installed and running.

Run the corresponding restore script directly on the server:

```bash
# VaultWarden
bash ~/scripts/setup-vaultwarden/restore.sh

# Mailcow
bash ~/scripts/setup-mailcow/restore.sh

# Chhoto URL
bash ~/scripts/setup-chhoto/restore.sh
```

The script fetches the list of available backups from the configured remote, lets you pick one, and restores it.



## Notes per service

### Nextcloud

To access admin page, use SSH tunneling. Execute this command:

```bash
ssh -L 9909:localhost:8080 root@IP
```

And then visit https://127.0.0.1:9909. 

There you can **enable backup** by providing a Borg remote storage. This is unfortunately not automatable at the moment and you need to look for the official documentation at https://github.com/nextcloud/all-in-one?tab=readme-ov-file#backup


### Security

Fail2ban + Cockpit is automatically setuped in addition to automatic security updates. Look in `.security` for more information. You can access Cockpit using SSH tunneling:

```
ssh -L 9909:127.0.0.1:9909 root@IP
```

**SSH accepts keys only** by default (`SSH_PASSWORD_LOGIN=no` in `.security`). The change is applied only after a key login for root has been seen, so it cannot lock you out. Cockpit is not affected: it is reached through the tunnel and checks the password itself. Anything else that signs in over SSH or SFTP with a password stops working: set `SSH_PASSWORD_LOGIN=yes` if you rely on that.

**Put your own addresses in `IGNORE_IPS`** (`.security`). An address banned twice within a week, by any jail, is banned for good on every port, SSH included. A ban is lifted with `fail2ban-client set recidive unbanip <address>`.

### Open ports

Every service listens on `127.0.0.1` and is published by Nginx. Each run of `./setup.sh` ends by listing the TCP ports that really answer on a public address, and fails if one of them is not expected (`ALLOWED_PUBLIC_PORTS` in `.security`).

That check catches a service that forgot `127.0.0.1`. It is not a firewall. A firewall on the server itself (`ufw`) is not enough either, because Docker publishes container ports before `ufw`'s rules are read: use the firewall your provider offers, outside the machine.

### Versions

The versions of everything this tool downloads (container images, `yq`, Nextcloud's compose file) are fixed in [`scripts/commons/versions.sh`](scripts/commons/versions.sh), with a digest or a checksum for each. An install therefore gives the same software next month as today, and a tag moved upstream cannot change it.

The other side of that: **the services do not update themselves.** To take a new release, raise the version in that file (the file says how), and install on a test server first. Operating-system packages, Docker and Nginx are upgraded automatically (`UPGRADE_ORIGINS` in `.security`).
