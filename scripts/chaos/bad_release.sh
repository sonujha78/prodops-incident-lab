#!/usr/bin/env bash
# Build a deliberately broken image. Modes: health | orders
set -euo pipefail
cd "$(dirname "$0")/../.."
mode="${1:?usage: bad_release.sh health|orders}"
tmp=$(mktemp -d); cp -r app/. "$tmp/"
case "$mode" in
  health) sed -i 's/store.ping()/raise RuntimeError("simulated bad release")/' "$tmp/main.py" ;;
  orders) sed -i 's/order = store.get_order(order_id)/raise RuntimeError("simulated bad release")/' "$tmp/main.py" ;;
  *) echo "unknown mode"; exit 1 ;;
esac
docker build -q -t "prodops-app:bad-$mode" "$tmp" >/dev/null
rm -rf "$tmp"
echo "Built prodops-app:bad-$mode"
