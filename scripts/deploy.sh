#!/usr/bin/env bash
# Blue-green deploy with health gate, smoke test, post-switch check and auto-rollback.
# Usage: scripts/deploy.sh <image:tag>
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE="${1:?usage: scripts/deploy.sh <image:tag>}"
DC="docker compose -f compose/compose.yaml --env-file compose/.env"
ENVF=compose/.env
UP=nginx/upstream/active.conf
log() { echo "[$(date +%H:%M:%S)] $*"; }

set_env() { if grep -q "^$1=" "$ENVF"; then sed -i "s|^$1=.*|$1=$2|" "$ENVF"; else echo "$1=$2" >> "$ENVF"; fi; }
write_upstream() { printf 'upstream api {\n    server api-%s:8000;\n}\n' "$1" > "$UP"; }
reload_nginx() { $DC exec -T nginx nginx -t -q && $DC exec -T nginx nginx -s reload; }
http_status() {  # status code of a path, requested from inside a container
  docker exec "$1" python -c "import urllib.request as r, urllib.error as e, sys
try: print(r.urlopen('http://localhost:8000' + sys.argv[1]).status)
except e.HTTPError as x: print(x.code)" "$2" 2>/dev/null || echo 000
}

mkdir -p nginx/upstream

# First run: bring up the whole stack on blue
if [ -z "$($DC ps -q nginx 2>/dev/null)" ]; then
  log "First deploy: starting stack on blue with $IMAGE"
  set_env BLUE_IMAGE "$IMAGE"; set_env WORKER_IMAGE "$IMAGE"
  write_upstream blue
  $DC up -d postgres redis api-blue worker nginx
  log "Done. Active: blue ($IMAGE)"
  exit 0
fi

active=$(grep -o 'api-[a-z]*' "$UP" | head -1 | cut -d- -f2)
if [ "$active" = blue ]; then new=green; else new=blue; fi
NEWC="prodops-api-$new-1"
NEWVAR="$(echo "$new" | tr a-z A-Z)_IMAGE"

abort() {
  log "DEPLOY FAILED: $1"
  docker logs --tail 5 "$NEWC" 2>&1 | sed 's/^/    /' || true
  $DC stop "api-$new" >/dev/null 2>&1 || true
  log "Traffic stayed on $active. Users were not affected."
  exit 1
}

log "Active: $active. Deploying $IMAGE to $new"
set_env "$NEWVAR" "$IMAGE"
$DC up -d --no-deps --force-recreate "api-$new" >/dev/null 2>&1

log "Waiting for $new to become healthy"
state=none
for _ in $(seq 1 30); do
  state=$(docker inspect -f '{{.State.Health.Status}}' "$NEWC" 2>/dev/null || echo none)
  [ "$state" = healthy ] || [ "$state" = unhealthy ] && break
  sleep 2
done
[ "$state" = healthy ] || abort "health check is '$state'"

[ "$(http_status "$NEWC" /health)" = 200 ] || abort "smoke test: /health did not return 200"
[ "$(http_status "$NEWC" /orders/0)" = 404 ] || abort "smoke test: /orders/0 did not return 404 (database path is broken)"
log "Health gate and smoke tests passed"

write_upstream "$new"; reload_nginx
log "Switched traffic to $new, verifying"
sleep 2
for _ in 1 2 3 4 5; do
  code=$(curl -s -o /dev/null -w '%{http_code}' localhost:8088/health || true)
  if [ "$code" != 200 ]; then
    write_upstream "$active"; reload_nginx
    abort "post-switch check returned $code, rolled traffic back to $active"
  fi
done

OLD_WORKER="$(grep '^WORKER_IMAGE=' "$ENVF" | cut -d= -f2)"
set_env WORKER_IMAGE "$IMAGE"
$DC up -d --no-deps worker >/dev/null 2>&1

revert_all() {
  log "WORKER GATE FAILED: $1"
  write_upstream "$active"; reload_nginx
  set_env WORKER_IMAGE "$OLD_WORKER"
  $DC up -d --no-deps worker >/dev/null 2>&1
  $DC stop "api-$new" >/dev/null 2>&1 || true
  log "Rolled back to $active ($OLD_WORKER). Users were not affected."
  exit 1
}

log "Worker gate: end-to-end order test, then 45s stability watch"
sleep 3
oid=$(curl -s -X POST localhost:8088/orders -H 'Content-Type: application/json' \
  -d '{"item":"deploy-check","quantity":1}' | grep -o '[0-9]\+' | head -1 || true)
status=pending
for _ in $(seq 1 10); do
  status=$(curl -s "localhost:8088/orders/${oid:-0}" | grep -o '"status":"[a-z]*"' | cut -d'"' -f4 || true)
  [ "$status" = processed ] && break
  sleep 1.5
done
[ "$status" = processed ] || revert_all "test order was not processed by the new worker"

for _ in $(seq 1 9); do
  sleep 5
  wstate=$(docker inspect -f '{{.State.Status}} {{.RestartCount}}' prodops-worker-1 2>/dev/null || echo "missing 0")
  [ "$wstate" = "running 0" ] || revert_all "worker unstable ($wstate)"
done
log "SUCCESS. Active: $new ($IMAGE). $active stays running for instant rollback."
