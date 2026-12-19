#!/usr/bin/env bash
# Simulate a human mistake: someone drops the orders table on the production database.
docker exec prodops-postgres-1 psql -U app -d orders -c "DROP TABLE orders"
