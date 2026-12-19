#!/usr/bin/env bash
# Restore the orders database from a backup file (default: the newest). Prints how long it took (RTO).
# Usage: scripts/restore.sh [backup-file]
set -euo pipefail
BACKUP_DIR="${BACKUP_DIR:-/opt/prodops/backups}"
file="${1:-$(ls -1t "$BACKUP_DIR"/orders-*.dump | head -1)}"
PG="docker exec -i prodops-postgres-1"

echo "Restoring from $file"
sha256sum -c "$file.sha256" --status
echo "Checksum OK"
start=$(date +%s)
$PG pg_restore -U app -d orders --clean --if-exists --no-owner --single-transaction < "$file"
echo "Restore finished in $(( $(date +%s) - start )) seconds"
