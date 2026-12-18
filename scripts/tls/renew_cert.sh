#!/usr/bin/env bash
# Renew the certificate and reload Nginx without downtime.
# Usage: scripts/tls/renew_cert.sh [valid_days]
#        scripts/tls/renew_cert.sh --if-needed     renew only when fewer than 30 days remain (for cron)
set -euo pipefail
cd "$(dirname "$0")/../.."
DC="docker compose -f compose/compose.yaml --env-file compose/.env"
CERT=nginx/certs/server.crt

if [ "${1:-}" = "--if-needed" ]; then
  if openssl x509 -in "$CERT" -noout -checkend $((30 * 86400)) >/dev/null; then
    echo "Certificate valid for more than 30 days, nothing to do"; exit 0
  fi
  set -- 90
fi

cp "$CERT" /tmp/server.crt.bak; cp nginx/certs/server.key /tmp/server.key.bak
scripts/tls/issue_cert.sh "${1:-90}"
if ! $DC exec -T nginx nginx -t -q; then
  cp /tmp/server.crt.bak "$CERT"; cp /tmp/server.key.bak nginx/certs/server.key
  echo "New certificate rejected by Nginx, old one restored"; exit 1
fi
$DC exec -T nginx nginx -s reload
sleep 1
echo "Nginx reloaded with the new certificate"
