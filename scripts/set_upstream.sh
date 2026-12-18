#!/usr/bin/env bash
# Point Nginx at a color and reload. Usage: scripts/set_upstream.sh blue|green
set -euo pipefail
cd "$(dirname "$0")/.."
color="${1:?usage: scripts/set_upstream.sh blue|green}"
DC="docker compose -f compose/compose.yaml --env-file compose/.env"
printf 'upstream api {\n    server api-%s:8000;\n}\n' "$color" > nginx/upstream/active.conf
$DC exec -T nginx nginx -t -q
$DC exec -T nginx nginx -s reload
sleep 1
echo "Upstream set to $color"
