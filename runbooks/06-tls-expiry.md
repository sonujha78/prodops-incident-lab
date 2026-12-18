# Incident 6: TLS certificate expiry

## Symptom
Browsers and API clients refuse to connect over HTTPS: "certificate has expired" (curl error 60).
Plain HTTP and the application itself keep working, so internal checks can look green.

## How to reproduce
    scripts/tls/renew_cert.sh 1          # certificate with one day left
    scripts/tls/renew_cert.sh expired    # certificate that expired yesterday

## How it is detected
- `CertExpiringSoon` (warning): fewer than 7 days left. In production use 21 days or more.
- `TLSProbeFailing` (critical): the HTTPS probe through Nginx fails.
- Behaviour found in the drill: once a certificate is expired, the expiry metric disappears, so the
  warning stops showing and only the probe alert remains. Never rely on the warning alone.

## Diagnosis (in this order)
1. Reproduce: `curl -sS --cacert nginx/certs/ca.crt https://localhost:8443/health`
2. Read the dates: `openssl x509 -in nginx/certs/server.crt -noout -dates`
3. Check what the server really presents (not just the file):
   `echo | openssl s_client -connect localhost:8443 -servername localhost -CAfile nginx/certs/ca.crt | grep "Verify return code"`

## Fix
    scripts/tls/renew_cert.sh 90
The script issues the certificate, tests the Nginx configuration, restores the old certificate if the
test fails, and reloads Nginx without dropping connections.

## Things learned while building this
1. A graceful Nginx reload keeps old workers alive for a moment, so a check run immediately after
   the reload can still show the old certificate. Wait a second before verifying (the script does).
2. Prometheus was reading a stale configuration file. `sed -i` replaces a file with a new one, and a
   Docker bind mount of a single file keeps pointing at the old one. The monitoring stack now mounts
   the whole `prometheus/` folder, and every reload is verified by checking the loaded jobs.

## Prevention
- Automate renewal, never rely on a calendar reminder. Daily cron entry:
      0 3 * * * cd ~/prodops-incident-lab && scripts/tls/renew_cert.sh --if-needed >> /var/log/prodops/tls-renew.log 2>&1
- Alert on days remaining AND on probe failure, from the point of view of a real client.
- In production, use an ACME client (for example certbot) with a public CA; this lab uses a local CA
  to practise the same renewal flow.

## Known gaps
- The private key is world-readable (mode 644) so the Nginx container can read it. Lab only.
  In production the key is owned by root with mode 600, or injected as a secret.
