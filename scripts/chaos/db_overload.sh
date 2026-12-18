#!/usr/bin/env bash
# Simulate a traffic spike on the slow /report endpoint: 60 parallel clients for 60 seconds.
cd "$(dirname "$0")/../.."
echo "Sending slow-query load for ${1:-60}s (60 parallel clients)..."
seq 1 100000 | timeout "${1:-60}" xargs -P 60 -I{} curl -s -o /dev/null -w '%{http_code}\n' --max-time 20 localhost:8088/report | sort | uniq -c
