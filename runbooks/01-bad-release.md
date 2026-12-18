# Incident 1: Bad release

## Symptom
A new version is deployed and users see errors (5xx) or the app does not respond.

## How to reproduce
    scripts/chaos/bad_release.sh health   # app starts but /health fails
    scripts/chaos/bad_release.sh orders   # /health passes but the database path fails
    scripts/deploy.sh prodops-app:bad-health

## How it is detected
1. Container health check: the new color never becomes healthy.
2. Smoke test: `/health` must return 200 and `/orders/0` must return 404 (proves the database path works).
3. Post-switch check: five requests through Nginx must return 200 after traffic moves.

## Response
- Gate 1 or 2 fails: the new color is stopped. Traffic never left the old version.
- Gate 3 fails: Nginx is switched back to the old color automatically.
- Bad release found later: `scripts/rollback.sh` moves traffic back in about one second, because the old color keeps running.

## Root cause analysis
    docker logs prodops-api-green-1 --tail 50

## Prevention
- Blue-green deployment with an automatic gate before any user sees the new version.
- Keep the previous version running as a standby for instant rollback.
- Add a smoke test for every critical dependency (database, queue).
- Test the deploy gates regularly with deliberately broken releases.
