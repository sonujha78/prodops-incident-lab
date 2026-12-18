#!/usr/bin/env bash
# Simulate a runaway log: write ~55 MB of error lines into the 64 MB log volume over 30 seconds.
set -euo pipefail
for _ in $(seq 1 11); do
  yes "$(date -Is) ERROR payment-gateway timeout, retrying immediately" | head -c 5242880 >> /var/log/prodops/runaway.log
  sleep 3
done
echo "Flood finished"
