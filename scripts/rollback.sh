#!/usr/bin/env bash
# Instant rollback: switch traffic back to the standby color.
set -euo pipefail
cd "$(dirname "$0")/.."
DC="docker compose -f compose/compose.yaml --env-file compose/.env"
UP=nginx/upstream/active.conf
active=$(grep -o 'api-[a-z]*' "$UP" | head -1 | cut -d- -f2)
if [ "$active" = blue ]; then prev=green; else prev=blue; fi
state=$(docker inspect -f '{{.State.Health.Status}}' "prodops-api-$prev-1" 2>/dev/null || echo none)
[ "$state" = healthy ] || { echo "Cannot roll back: $prev is '$state'"; exit 1; }
printf 'upstream api {\n    server api-%s:8000;\n}\n' "$prev" > "$UP"
$DC exec -T nginx nginx -t -q && $DC exec -T nginx nginx -s reload
IMG=$(grep "^$(echo "$prev" | tr a-z A-Z)_IMAGE=" compose/.env | cut -d= -f2)
sed -i "s|^WORKER_IMAGE=.*|WORKER_IMAGE=$IMG|" compose/.env
$DC up -d --no-deps worker >/dev/null 2>&1
echo "Rolled back: $active -> $prev ($IMG)"
