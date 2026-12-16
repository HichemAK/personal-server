#!/bin/bash
# config-nginx.sh
set -euo pipefail

echo "=== Nginx Configuration for MailCow ==="
echo ""

MAILCOW_HOSTNAME="${MAILCOW_FQDN}"

sudo rm -f /etc/nginx/conf.d/mailcow.conf
issue_certificate "$MAILCOW_HOSTNAME"

sudo tee /etc/nginx/conf.d/mailcow.conf > /dev/null <<EOF
server {
  listen 80 default_server;
  listen [::]:80 default_server;
  server_name $MAILCOW_HOSTNAME autodiscover.* autoconfig.*;
  return 301 https://\$host\$request_uri;
}
server {
  listen 443 ssl http2;
  listen [::]:443 ssl http2;
  server_name $MAILCOW_HOSTNAME autodiscover.* autoconfig.*;

  ssl_certificate /etc/letsencrypt/live/${MAILCOW_HOSTNAME}/fullchain.pem;   # managed by certbot on host machine
  ssl_certificate_key /etc/letsencrypt/live/${MAILCOW_HOSTNAME}/privkey.pem; # managed by certbot on host machine

  # Protocols (TLS 1.2 and 1.3), session settings and HSTS, same as every other site
  include /etc/nginx/snippets/personal-server-tls.conf;

  # See https://ssl-config.mozilla.org/#server=nginx for the latest ssl settings recommendations
  ssl_ciphers HIGH:!aNULL:!MD5:!SHA1:!kRSA;
  ssl_prefer_server_ciphers off;

  location /Microsoft-Server-ActiveSync {
    proxy_pass http://127.0.0.1:8090/Microsoft-Server-ActiveSync;
    proxy_set_header Host \$http_host;
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto \$scheme;
    proxy_connect_timeout 75;
    proxy_send_timeout 3650;
    proxy_read_timeout 3650;
    proxy_buffers 64 512k; # Needed since the 2022-04 Update for SOGo
    client_body_buffer_size 512k;
    client_max_body_size 0;
  }

  location / {
    proxy_pass http://127.0.0.1:8090/;
    proxy_set_header Host \$http_host;
    proxy_set_header X-Real-IP \$remote_addr;
    proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto \$scheme;
    client_max_body_size 0;
  # The following Proxy Buffers has to be set if you want to use SOGo after the 2022-04 (April 2022) Update
  # Otherwise a Login will fail like this: https://github.com/mailcow/mailcow-dockerized/issues/4537
    proxy_buffer_size 128k;
    proxy_buffers 64 512k;
    proxy_busy_buffers_size 512k;
  }
}
EOF

sudo nginx -t

cp /etc/letsencrypt/live/$MAILCOW_HOSTNAME/fullchain.pem /opt/mailcow-dockerized/data/assets/ssl/cert.pem
cp /etc/letsencrypt/live/$MAILCOW_HOSTNAME/privkey.pem /opt/mailcow-dockerized/data/assets/ssl/key.pem
postfix_c=$(docker ps -qaf name=postfix-mailcow)
dovecot_c=$(docker ps -qaf name=dovecot-mailcow)
nginx_c=$(docker ps -qaf name=nginx-mailcow)
docker restart ${postfix_c} ${dovecot_c} ${nginx_c}

# The copy above is made once. Certificates are renewed about every 60 days:
# certbot runs this hook after each successful renewal, so the mail ports get
# the new certificate too and do not go on serving the old one until it expires.
sudo mkdir -p /etc/letsencrypt/renewal-hooks/deploy
sudo tee /etc/letsencrypt/renewal-hooks/deploy/personal-server-mailcow.sh > /dev/null <<EOF
#!/bin/sh
# Written by personal-server (setup-mailcow/config-nginx.sh).
[ "\$RENEWED_LINEAGE" = "/etc/letsencrypt/live/${MAILCOW_HOSTNAME}" ] || exit 0
cp "\$RENEWED_LINEAGE/fullchain.pem" /opt/mailcow-dockerized/data/assets/ssl/cert.pem
cp "\$RENEWED_LINEAGE/privkey.pem" /opt/mailcow-dockerized/data/assets/ssl/key.pem
docker restart \$(docker ps -qaf name=postfix-mailcow) \$(docker ps -qaf name=dovecot-mailcow) \$(docker ps -qaf name=nginx-mailcow)
EOF
sudo chmod 755 /etc/letsencrypt/renewal-hooks/deploy/personal-server-mailcow.sh

echo "✓ Nginx configured for MailCow"
