# Incident 2: Nginx returns 502 Bad Gateway

## Symptom
Users get "502 Bad Gateway". The application containers look healthy.

## How to reproduce
    scripts/chaos/wrong_port.sh

## How it is detected
- Alert `ServiceDown` (critical): the probe through Nginx fails for 30 seconds.
- `HighErrorRate` does NOT fire, because Nginx produces the 502, not the app, so the app's own
  metrics never see it. This is why a probe that behaves like a user is needed.

## Diagnosis (in this order)
1. Confirm the symptom: `curl -i localhost:8088/health`
2. Read the proxy error log: `docker logs prodops-nginx-1 --tail 20`
   "connect() failed (111: Connection refused) while connecting to upstream" means Nginx reaches
   the host but nothing listens on that port.
3. Check what Nginx points at: `cat nginx/upstream/active.conf`
4. Check the app is really fine: `docker ps` and `docker inspect -f '{{.State.Health.Status}}' prodops-api-blue-1`

## Fix
    scripts/set_upstream.sh blue     # or green, whichever is the active color

## Prevention
- Never edit the upstream file by hand: only `deploy.sh`, `rollback.sh` and `set_upstream.sh` write it.
- `deploy.sh` verifies traffic through Nginx after every switch and rolls back by itself.
- Keep the black-box probe alert, since it catches failures the app cannot see.
