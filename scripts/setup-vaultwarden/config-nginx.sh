#!/bin/bash
# config-nginx.sh
set -euo pipefail

echo "=== Nginx Configuration for VaultWarden ==="
echo ""

SERVER="${VAULTWARDEN_FQDN}"
sudo rm -f /etc/nginx/conf.d/vaultwarden.conf
issue_certificate "$SERVER"

# Optional: serve the admin page to chosen addresses only.
VW_ADMIN_LOCATION=""
if [ -n "${VAULTWARDEN_ADMIN_ALLOW_IPS:-}" ]; then
    VW_ADMIN_RULES=""
    for VW_ADMIN_IP in ${VAULTWARDEN_ADMIN_ALLOW_IPS}; do
        if ! [[ "$VW_ADMIN_IP" =~ ^[0-9A-Fa-f:./]+$ ]]; then
            echo "Error: '${VW_ADMIN_IP}' in VAULTWARDEN_ADMIN_ALLOW_IPS is not an IP address or range." >&2
            exit 1
        fi
        VW_ADMIN_RULES="${VW_ADMIN_RULES}allow ${VW_ADMIN_IP}; "
    done
    VW_ADMIN_LOCATION="location /admin { ${VW_ADMIN_RULES}deny all; proxy_pass http://127.0.0.1:8000; }"
fi

sudo tee /etc/nginx/conf.d/vaultwarden.conf > /dev/null <<EOF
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

  client_max_body_size 100m;
  proxy_set_header Host \$host;
  proxy_set_header X-Forwarded-Proto https;
  proxy_set_header X-Real-IP \$remote_addr;

  location /notifications/hub/negotiate { proxy_pass http://127.0.0.1:8000; }
  location /notifications/hub          { proxy_set_header Upgrade \$http_upgrade; proxy_set_header Connection "upgrade"; proxy_pass http://127.0.0.1:8000; }
  $VW_ADMIN_LOCATION
  location / { proxy_pass http://127.0.0.1:8000; }
}
EOF

sudo nginx -t

echo "✓ Nginx configured for VaultWarden"
