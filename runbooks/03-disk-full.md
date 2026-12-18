# Incident 3: Disk fills up from runaway logs

## Symptom
Writes fail with "No space left on device". Services crash, databases refuse writes.

## How to reproduce
    scripts/chaos/log_flood.sh      # fills the 64 MB log volume in 30 seconds

## How it is detected
- `LogVolumeWillFillSoon` (predict_linear): fires BEFORE the disk is full, from the growth trend.
- `LogVolumeFilling`: usage above 80%.
- In production the `for:` durations would be minutes, not seconds.

## Diagnosis (in this order)
1. Which filesystem is full: `df -h`
2. What is using it: `du -xh --max-depth=1 /var/log/prodops | sort -h | tail`
3. Why: `tail -3 /var/log/prodops/runaway.log` (the same error repeating means a retry loop)
4. Space not freed after deleting a file: a process still holds it open, find it with `sudo lsof +L1`

## Fix
- Truncate, never delete, a log that a running process writes to: `truncate -s 0 <file>`
- Then fix the root cause: here, a service retrying a failing call with no back-off.

## Prevention
- logrotate with size limits (`ansible/site.yml` installs it). It only runs when its timer runs,
  so a fast flood still needs the alerts above.
- Docker `json-file` rotation (`max-size: 10m`, `max-file: 3`) in `compose/compose.yaml`.
- Put logs on their own volume so a flood cannot take down the OS or the database disk.
- Alert on the growth trend, not only on a fixed percentage.
