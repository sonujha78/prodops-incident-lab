#!/usr/bin/env bash
# Issue the lab's TLS certificate from a local CA.
# Usage: scripts/tls/issue_cert.sh [valid_days]   normal certificate (default 90 days)
#        scripts/tls/issue_cert.sh expired         certificate that expired yesterday (for the drill)
set -euo pipefail
cd "$(dirname "$0")/../.."
D=nginx/certs
mode="${1:-90}"
mkdir -p "$D/ca-db"

if [ ! -f "$D/ca.key" ]; then
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "$D/ca.key" -out "$D/ca.crt" -days 3650 \
    -subj "/CN=ProdOps Lab CA" \
    -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null
  : > "$D/ca-db/index.txt"; echo 1000 > "$D/ca-db/serial"
  echo "Created local CA"
fi

cat > "$D/ca.cnf" << CNF
[ ca ]
default_ca = lab
[ lab ]
database = $D/ca-db/index.txt
new_certs_dir = $D/ca-db
serial = $D/ca-db/serial
private_key = $D/ca.key
certificate = $D/ca.crt
default_md = sha256
policy = policy_any
unique_subject = no
copy_extensions = copy
[ policy_any ]
commonName = supplied
CNF

openssl req -new -newkey rsa:2048 -nodes -keyout "$D/server.key" -out "$D/server.csr" -subj "/CN=nginx" \
  -addext "subjectAltName=DNS:nginx,DNS:localhost,IP:127.0.0.1" 2>/dev/null

if [ "$mode" = expired ]; then
  start=$(date -u -d '10 days ago' +%y%m%d%H%M%SZ); end=$(date -u -d '1 day ago' +%y%m%d%H%M%SZ)
  openssl ca -batch -config "$D/ca.cnf" -in "$D/server.csr" -out "$D/server.crt" -notext \
    -startdate "$start" -enddate "$end" 2>/dev/null
else
  openssl ca -batch -config "$D/ca.cnf" -in "$D/server.csr" -out "$D/server.crt" -notext -days "$mode" 2>/dev/null
fi
rm -f "$D/server.csr"
chmod 644 "$D/server.key"   # lab only: the Nginx container user must be able to read it
echo "Issued certificate: $(openssl x509 -in "$D/server.crt" -noout -enddate)"
