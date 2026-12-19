# Incident 7: Data loss (table dropped by mistake) and restore

## Symptom
Requests that touch the data fail with HTTP 500 ("relation does not exist"), while `/health` still
returns 200. The service looks alive but the data is gone.

## How to reproduce
    scripts/backup.sh                 # take a backup first
    scripts/chaos/drop_table.sh       # simulate the mistake

## What happened in the drill (real numbers)
- 237 orders existed at backup time, 20 more arrived afterwards (257 total), then the table was dropped.
- `GET /orders/1` returned 500, `GET /health` returned 200: the health check cannot see lost data.
- After the restore there were 237 orders again. The 20 later orders were lost. That loss is the RPO.
- `HighErrorRate` was still only "pending" 90 seconds after the drop, so alerting was slow.

## RPO and RTO
- RPO (data you can lose) = time since the last backup. With an hourly backup it is at most 1 hour.
- RTO (time to recover) grows with data size. Measured here with a restore of a larger database:
  - database size 138 MB (2,000,000 extra rows), backup file 43M
  - backup took 3 s, restore took 1 s
  - With the small drill database (237 rows) the restore took under 1 second, which says nothing about
    real recovery time. Always measure with realistic data.

## Detection
- A user-visible symptom first, then `HighErrorRate` (needs more than a minute, see gaps).
- `BackupTooOld` (critical) fires when the newest backup is older than 26 hours. Tested by faking
  a 30-hour-old backup timestamp. `BackupMissing` fires when no backup was ever reported.

## Diagnosis (in this order)
1. See the error: `docker logs prodops-api-blue-1 --tail 50 | grep "does not exist"`
2. Confirm in the database: `docker exec prodops-postgres-1 psql -U app -d orders -c '\dt'`
3. Find the newest usable backup: `ls -lt /opt/prodops/backups`

## Fix
    scripts/restore.sh                       # newest backup, checksum verified first
    scripts/restore.sh /opt/prodops/backups/<file>.dump   # a specific one
The restore runs in a single transaction, so it either completes or changes nothing.

## Restore test
    scripts/restore_test.sh
Restores the newest backup into a scratch database and counts rows. A backup that has never been
restored is not a backup. `backup.sh` also verifies that every dump can be read back.

## Prevention
- Run `scripts/backup.sh` on a schedule (hourly for a one-hour RPO):
      0 * * * * cd ~/prodops-incident-lab && scripts/backup.sh >> /var/log/prodops/backup.log 2>&1
- Back up before every deploy that changes the database.
- Keep the newest 7 backups (retention is built in), verify with checksums, run the restore test often.
- Database users that applications use should not be able to drop tables.

## Known gaps (next improvements)
- Backups sit on the same machine as the database. If the disk is lost, so are the backups. Copy them
  to separate storage (for example object storage) and encrypt them.
- Logical dumps only allow restoring to the moment of the dump. Point-in-time recovery needs WAL
  archiving, which would shrink the RPO from an hour to seconds.
- After a restore the ID sequence goes back too: the IDs of the lost orders are handed out again,
  which can confuse customers or other systems that saw them.
- Detection took more than 90 seconds. A probe that requests a known record and expects 404 or 200
  (the same check the deploy script runs) would alert within a minute.
