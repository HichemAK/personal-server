#!/bin/bash
# config-nginx.sh
set -euo pipefail

echo "=== Nginx Configuration for Chhoto URL ==="

SERVER="${CHHOTO_FQDN}"
sudo rm -f /etc/nginx/conf.d/chhoto.conf
issue_certificate "$SERVER"

sudo tee /etc/nginx/conf.d/chhoto.conf > /dev/null <<EOF
server {
  listen 80;
  listen [::]:80;
  server_name $SERVER;
  location /.well-known/acme-challenge/ { root /var/www/_letsencrypt; }
  location / { return 301 https://\$host\$request_uri; }
}
server {
  listen 443 ssl http2;
  listen [::]:443 ssl http2;
  server_name $SERVER;

  ssl_certificate     /etc/letsencrypt/live/$SERVER/fullchain.pem;
  ssl_certificate_key /etc/letsencrypt/live/$SERVER/privkey.pem;
  include /etc/nginx/snippets/personal-server-tls.conf;

  access_log /var/log/nginx/chhoto-access.log;

  proxy_set_header Host \$host;
  proxy_set_header X-Forwarded-Proto https;
  proxy_set_header X-Real-IP \$remote_addr;
  proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;

  location / { proxy_pass http://127.0.0.1:4567; }
}
EOF

sudo nginx -t

echo "✓ Nginx configured for Chhoto URL"
