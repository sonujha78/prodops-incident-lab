#!/usr/bin/env bash
# Logical backup of the orders database. Keeps the newest 7 backups and publishes a metric for alerting.
set -euo pipefail
BACKUP_DIR="${BACKUP_DIR:-/opt/prodops/backups}"
METRICS_DIR="${METRICS_DIR:-/opt/prodops/metrics}"
KEEP="${KEEP:-7}"
PG="docker exec -i prodops-postgres-1"
ts=$(date +%Y%m%d-%H%M%S)
file="$BACKUP_DIR/orders-$ts.dump"

$PG pg_dump -U app -Fc orders > "$file.partial"
# A backup only counts if it can be read back
$PG pg_restore --list < "$file.partial" > /dev/null
mv "$file.partial" "$file"
sha256sum "$file" > "$file.sha256"
size=$(stat -c %s "$file")

# Retention: keep the newest $KEEP backups
ls -1t "$BACKUP_DIR"/orders-*.dump | tail -n +$((KEEP + 1)) | while read -r old; do rm -f "$old" "$old.sha256"; done

# Publish metrics for Prometheus (node_exporter textfile collector)
mkdir -p "$METRICS_DIR"
cat > "$METRICS_DIR/backup.prom.tmp" << EOM
# HELP backup_last_success_timestamp_seconds Unix time of the last successful backup
# TYPE backup_last_success_timestamp_seconds gauge
backup_last_success_timestamp_seconds $(date +%s)
# HELP backup_last_size_bytes Size of the last backup file
# TYPE backup_last_size_bytes gauge
backup_last_size_bytes $size
EOM
mv "$METRICS_DIR/backup.prom.tmp" "$METRICS_DIR/backup.prom"
echo "Backup written: $file ($size bytes)"
