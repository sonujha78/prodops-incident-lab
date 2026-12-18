#!/usr/bin/env bash
# Simulate a bad config change: Nginx points at the wrong port. Result: 502 Bad Gateway.
set -euo pipefail
cd "$(dirname "$0")/../.."
DC="docker compose -f compose/compose.yaml --env-file compose/.env"
host=$(grep -o 'api-[a-z]*' nginx/upstream/active.conf | head -1)
printf 'upstream api {\n    server %s:9999;\n}\n' "$host" > nginx/upstream/active.conf
$DC exec -T nginx nginx -t -q
$DC exec -T nginx nginx -s reload
sleep 1
echo "Chaos applied: Nginx now points to $host:9999"
