# Incident 5: Database connection exhaustion

## Symptom
Many requests fail with HTTP 500, sometimes even `/health`. Application logs say
"FATAL: sorry, too many clients already". Even `psql` on the database server cannot connect.

## How to reproduce
    echo "DB_ADDR=postgres:5432" >> compose/.env     # app bypasses the connection pool
    scripts/deploy.sh prodops-app:v3
    scripts/chaos/db_overload.sh 100                 # 60 parallel clients on a slow endpoint

## What happened in the drill (real numbers)
- PostgreSQL was limited to 20 connections. The slow endpoint holds a connection for 0.5 s.
- Without pooling, 17,061 of about 18,800 requests (91%) failed with HTTP 500 in 100 seconds.
- The database log contained 3,932 "too many clients" errors.
- With PgBouncer, 1,180 of 1,180 requests succeeded in 60 seconds, using 11 database connections.
  The price is latency: requests wait in a queue instead of failing.

## How it is detected
- `HighErrorRate` and `ServiceDown` fired (symptom alerts).
- `PostgresConnectionsHigh` (cause alert, usage above 80%) did NOT fire during the drill.
  Real cause, found later while building incident 6: Prometheus was reading a stale copy of its
  configuration (a single-file bind mount stops following a file that `sed -i` replaces), so the
  PostgreSQL scrape job was never loaded. Verified on 2026-12-19: holding connections open up to about 95% usage made PostgresConnectionsHigh fire.
  A second risk remains: the exporter uses the same database user and the same 20 slots.

## Diagnosis (in this order)
1. Confirm the error: `docker logs prodops-postgres-1 --tail 50 | grep "too many clients"`
2. If `psql` cannot connect either, stop the source of connections first: roll back
   (`scripts/rollback.sh`) or stop the API container, then inspect.
3. Who holds the connections:
   `select state, count(*) from pg_stat_activity group by 1;`
   Many `active` means slow queries. Many `idle` or `idle in transaction` means leaked connections.
4. What changed recently: `git log --oneline -5` and the deploy history.

## Fix
- Emergency: roll back or stop the traffic source, then terminate stuck sessions with
  `select pg_terminate_backend(pid) from pg_stat_activity where state = 'idle in transaction';`
- Permanent: all application traffic goes through PgBouncer (transaction pooling, pool size 10).
  Shipped as a one-line configuration change with the blue-green deploy, no downtime.

## Prevention
- Pool connections: PgBouncer between the application and PostgreSQL.
- The application must not use server-side prepared statements with transaction pooling
  (`prepare_threshold=None` in `app/store.py`).
- Set a connection limit and alert on usage trend, not only on errors.
- Keep slow queries off the request path, or give them their own pool.

## Known gaps (next improvements)
- Use a separate monitoring database role with reserved connections, so metrics survive an incident.
- The application should use a non-superuser database role.
- PgBouncer has no metrics yet (a PgBouncer exporter would show queue wait time).
