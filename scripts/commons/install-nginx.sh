#!/bin/bash
# install-nginx.sh
set -euo pipefail

if nginx -v 2>/dev/null; then
  echo "nginx already installed!"
else
  . /etc/os-release
  sudo apt install curl gnupg2 ca-certificates lsb-release debian-archive-keyring certbot python3-certbot-nginx -y
  curl https://nginx.org/keys/nginx_signing.key | gpg --dearmor \
      | sudo tee /usr/share/keyrings/nginx-archive-keyring.gpg >/dev/null
  # nginx.org publishes one repository per distribution (debian, ubuntu)
  echo "deb [signed-by=/usr/share/keyrings/nginx-archive-keyring.gpg] \
https://nginx.org/packages/${ID} `lsb_release -cs` nginx" \
      | sudo tee /etc/apt/sources.list.d/nginx.list
  echo -e "Package: *\nPin: origin nginx.org\nPin: release o=nginx\nPin-Priority: 900\n" \
      | sudo tee /etc/apt/preferences.d/99nginx
  sudo apt update
  sudo apt install nginx -y

  # --- auto-restart setup ---
  sudo systemctl enable nginx

  sudo mkdir -p /etc/systemd/system/nginx.service.d
  sudo tee /etc/systemd/system/nginx.service.d/override.conf > /dev/null <<'EOF'
[Service]
Restart=always
RestartSec=30s
EOF

  sudo systemctl daemon-reload
  sudo systemctl restart nginx

  echo "✓ Nginx installed"
fi

# The two files below are (re)written on every run, so a server set up with an
# older version of this script gets them too.

# --- TLS settings shared by every site ---
sudo mkdir -p /etc/nginx/snippets
sudo tee /etc/nginx/snippets/personal-server-tls.conf > /dev/null <<'EOF'
# Written by personal-server (commons/install-nginx.sh). Included by each site.
ssl_protocols TLSv1.2 TLSv1.3;
ssl_session_timeout 1d;
ssl_session_cache shared:PS_TLS:10m;
ssl_session_tickets off;

# Tell browsers to use HTTPS only for this name, for one year.
add_header Strict-Transport-Security "max-age=31536000" always;
EOF

# --- Reload Nginx when a certificate is renewed ---
# certbot runs every executable in this folder after each successful renewal.
# Without it a renewed certificate sits on disk while Nginx keeps serving the old one.
sudo mkdir -p /etc/letsencrypt/renewal-hooks/deploy
sudo tee /etc/letsencrypt/renewal-hooks/deploy/personal-server-reload-nginx.sh > /dev/null <<'EOF'
#!/bin/sh
# Written by personal-server (commons/install-nginx.sh).
systemctl reload nginx
EOF
sudo chmod 755 /etc/letsencrypt/renewal-hooks/deploy/personal-server-reload-nginx.sh
