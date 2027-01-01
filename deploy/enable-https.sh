#!/usr/bin/env bash
# Issue a Let's Encrypt certificate for cansay.com after DNS points to this server.
# Usage: bash /opt/cansays/deploy/enable-https.sh [contact-email]
set -euo pipefail

cd /opt/cansays
EMAIL="${1:-$(grep -E '^FROM_EMAIL=' backend/.env | cut -d= -f2-)}"
if [ -z "$EMAIL" ]; then
  echo "Please provide a contact email: bash $0 you@example.com" >&2
  exit 1
fi

nginx -t
certbot --nginx -d cansay.com --agree-tos --redirect --non-interactive --email "$EMAIL"
systemctl enable --now certbot.timer
echo "HTTPS enabled for cansay.com. Verify with: curl -I https://cansays.com/health"
