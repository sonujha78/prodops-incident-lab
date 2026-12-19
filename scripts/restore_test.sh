#!/usr/bin/env bash
# Prove a backup is usable: restore the newest one into a scratch database and count rows.
# A backup that has never been restored is not a backup.
set -euo pipefail
BACKUP_DIR="${BACKUP_DIR:-/opt/prodops/backups}"
file=$(ls -1t "$BACKUP_DIR"/orders-*.dump | head -1)
PG="docker exec -i prodops-postgres-1"

$PG psql -U app -d orders -qc "DROP DATABASE IF EXISTS orders_restore_test" -c "CREATE DATABASE orders_restore_test"
$PG pg_restore -U app -d orders_restore_test --no-owner < "$file"
rows=$($PG psql -U app -d orders_restore_test -Atc "select count(*) from orders")
$PG psql -U app -d orders -qc "DROP DATABASE orders_restore_test"
echo "Restore test passed: $file contains $rows orders"
