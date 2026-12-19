# ProdOps Incident Lab

[![CI](https://github.com/sonujha78/prodops-incident-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/sonujha78/prodops-incident-lab/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

A small production-style platform on one Ubuntu machine, built to **break on purpose and fix**.
Nine incidents that DevOps and SRE engineers handle in day-to-day operations are reproduced, detected by
monitoring, diagnosed, fixed and written up as runbooks: bad releases, 502 errors, full disks, memory leaks,
database connection exhaustion, expired TLS certificates, data loss, leaked secrets and configuration drift.

> **Honest scope.** This is a self-built lab with simulated incidents on a single machine. It is not production
> experience. What it shows is how I approach operations: automate, monitor, prove every control by triggering it,
> and write down what happened. All numbers below come from drills I ran on my own laptop.

## Table of contents

1. [Why I built this](#why-i-built-this)
2. [What it does](#what-it-does)
3. [Architecture](#architecture)
4. [Tech stack](#tech-stack)
5. [Repository layout](#repository-layout)
6. [Quick start](#quick-start)
7. [The nine incidents](#the-nine-incidents)
8. [What went wrong while building it](#what-went-wrong-while-building-it)
9. [Security notes](#security-notes)
10. [Limitations and next steps](#limitations-and-next-steps)
11. [How this was built](#how-this-was-built)
12. [Cleaning up](#cleaning-up)

## Why I built this

I am early in my DevOps career. Interviews for DevOps roles keep asking the same kind of question:
*"Production is down, what do you check first?"* I could describe tools, but I had not practised the **loop**
that on-call engineers live in: something breaks, an alert fires (or does not), you diagnose, you fix, and you
make sure it cannot happen the same way again.

Tutorials usually show the happy path, so I built a platform and then deliberately broke it nine different ways.
Each incident follows the same loop and ends with a runbook in [`runbooks/`](runbooks):

```mermaid
flowchart LR
  A["Reproduce<br/>chaos script"] --> B["Detect<br/>alert or dashboard"]
  B --> C["Diagnose<br/>logs, metrics, commands"]
  C --> D["Fix<br/>and verify"]
  D --> E["Prevent<br/>automation, gates, alerts"]
  E --> F["Write the runbook<br/>with real numbers"]
```

Kubernetes and OpenShift are left out on purpose: they need far more resources, and I had already worked with them
in other projects. Docker Compose keeps the focus on operations rather than cluster setup.

## What it does

A tiny **order service** (an API plus a background worker) runs behind Nginx. Everything around it is what makes it
"production-like":

- **Zero-downtime deploys** (blue-green) with health gates, smoke tests, a worker gate and automatic rollback.
- **CI pipeline** that lints, tests, scans for secrets and vulnerabilities, and only then publishes the image.
- **Observability**: metrics, logs, dashboards and alerts, including a black-box probe that behaves like a user.
- **Infrastructure as code**: Terraform for Docker networks and volumes, Ansible for host configuration.
- **Safety nets**: connection pooling, memory limits, log rotation, TLS renewal, backups with restore tests,
  secret scanning, Dependabot and a configuration drift check.

## Architecture

```mermaid
flowchart LR
  user["Client"] -->|"HTTP 8088 / HTTPS 8443"| nginx["Nginx<br/>reverse proxy and TLS"]

  subgraph app["Application stack (Docker Compose)"]
    nginx -->|"active color"| blue["api-blue<br/>FastAPI"]
    nginx -.->|"standby color"| green["api-green<br/>FastAPI"]
    blue --> pgb["PgBouncer<br/>pool of 10"]
    green --> pgb
    pgb --> pg[("PostgreSQL 16<br/>limit 20 connections")]
    blue --> redis[("Redis<br/>job queue")]
    green --> redis
    redis --> worker["Worker"]
    worker --> pgb
  end

  subgraph obs["Observability stack"]
    prom["Prometheus"]
    am["Alertmanager"]
    graf["Grafana"]
    loki[("Loki")]
    alloy["Alloy<br/>log collector"]
    bb["Blackbox exporter<br/>user-like probes"]
    ne["node-exporter"]
    cad["cAdvisor"]
    pge["postgres-exporter"]
  end

  prom -->|"scrape /metrics"| blue
  prom -->|"scrape /metrics"| green
  prom --> ne
  prom --> cad
  prom --> pge
  pge --> pg
  prom --> bb
  bb -->|"HTTP and HTTPS probes"| nginx
  prom -->|"alerts"| am
  graf -->|"queries"| prom
  graf -->|"queries"| loki
  alloy -->|"container logs"| loki

  scripts["Host scripts<br/>backup, drift check"] -->|"textfile metrics"| ne
```

### CI pipeline

```mermaid
flowchart LR
  push["Push or pull request"] --> test["test<br/>ruff and pytest"]
  push --> secrets["secret-scan<br/>Gitleaks"]
  test --> build["build-scan-push"]
  secrets --> build
  build --> b1["Build image"]
  b1 --> b2["Trivy scan<br/>fail on fixable HIGH or CRITICAL"]
  b2 --> b3{"On main branch?"}
  b3 -->|"yes"| b4["Push to GitHub<br/>Container Registry"]
  b3 -->|"no, pull request"| b5["Stop: nothing is published"]
```

### Blue-green deployment with gates

```mermaid
sequenceDiagram
  participant Op as Operator
  participant D as deploy.sh
  participant N as New color
  participant X as Nginx
  participant W as Worker

  Op->>D: deploy image
  D->>N: start next to the live color
  D->>N: gate 1, health check
  D->>N: gate 2, smoke tests
  alt gates fail
    D-->>Op: abort, traffic never moved
  else gates pass
    D->>X: switch upstream and reload
    D->>X: gate 3, five checks through Nginx
    D->>W: start worker with the new image
    D->>W: gate 4, test order and 45s stability watch
    alt worker unstable
      D->>X: switch back, restore old worker
      D-->>Op: rolled back automatically
    else stable
      D-->>Op: success, old color kept for instant rollback
    end
  end
```

## Tech stack

| Area | Tools |
| --- | --- |
| Application | Python 3.14, FastAPI, PostgreSQL 16, Redis 7, PgBouncer 1.24 |
| Containers | Docker, Docker Compose |
| Traffic | Nginx 1.28 (reverse proxy, TLS, blue-green switch) |
| Infrastructure as code | Terraform with the Docker provider, Ansible |
| CI and supply chain | GitHub Actions (actions pinned to commit SHAs), GitHub Container Registry, Gitleaks, Trivy, Dependabot |
| Metrics and alerts | Prometheus, Alertmanager, node-exporter, cAdvisor, blackbox exporter, postgres-exporter |
| Logs and dashboards | Loki, Grafana Alloy, Grafana |
| Scripting | Bash (deploy, rollback, backup, restore, drift check, chaos scripts) |

Image and tool versions are pinned in the Compose files, Dockerfiles and workflow.

## Repository layout

```text
app/                FastAPI order API and worker, tests, Dockerfile
compose/            Compose stack: blue/green API, worker, Nginx, PostgreSQL, Redis, PgBouncer
nginx/              Nginx configuration (TLS certificates and the active upstream are generated, git-ignored)
pgbouncer/          PgBouncer image (Debian package) and configuration
terraform/          Docker network and volumes (state is local and git-ignored)
ansible/            Host setup: tools, directories, log rotation
monitoring/         Prometheus, Alertmanager, Grafana, Loki, Alloy and exporters
scripts/            deploy, rollback, backup, restore, drift check, tls/, hooks/, chaos/
runbooks/           One runbook per incident (01 to 09)
docs/screenshots/   Evidence from the drills
.github/            CI workflow and Dependabot configuration
```

## Quick start

Developed on Ubuntu with Docker (Compose plugin), Terraform, Ansible, Python 3, `jq`, `curl` and `openssl`.
Needs about 3 GB of free RAM and 5 GB of disk. Ports used on localhost: 8088, 8443, 3001, 9091, 9093.

```bash
git clone https://github.com/sonujha78/prodops-incident-lab.git
cd prodops-incident-lab

# 1. Secrets (generated locally, never committed)
cp compose/.env.example compose/.env
cp monitoring/.env.example monitoring/.env
PASS=$(openssl rand -hex 16)
sed -i "s/^POSTGRES_PASSWORD=.*/POSTGRES_PASSWORD=$PASS/" compose/.env monitoring/.env
sed -i "s/^GRAFANA_PASSWORD=.*/GRAFANA_PASSWORD=$(openssl rand -hex 12)/" monitoring/.env

# 2. Infrastructure: Docker network and database volume
terraform -chdir=terraform init
terraform -chdir=terraform apply -auto-approve

# 3. Host setup: tools, folders, log rotation (asks for your sudo password)
ansible-playbook -i ansible/inventory.ini ansible/site.yml -K

# 4. TLS certificate from a local CA
scripts/tls/issue_cert.sh 90

# 5. Build the app image and deploy it (first run starts the whole stack on "blue")
docker build -t prodops-app:v3 app
scripts/deploy.sh prodops-app:v3

# 6. Monitoring stack
docker compose -f monitoring/compose.yaml up -d
```

Check that it works:

```bash
curl -s localhost:8088/health                                   # {"status":"ok"}
curl -s --cacert nginx/certs/ca.crt https://localhost:8443/health
curl -s -X POST localhost:8088/orders -H 'Content-Type: application/json' -d '{"item":"book","quantity":1}'
```

Grafana: <http://localhost:3001> (user `admin`, password in `monitoring/.env`), dashboard **ProdOps Overview**.
Prometheus: <http://localhost:9091>. Alertmanager: <http://localhost:9093>.

> **Note on the Ansible inventory:** `ansible/inventory.ini` points Ansible at `/usr/bin/sudo.ws`, because the
> Ubuntu release I used ships a newer `sudo` whose password prompt Ansible does not recognise. On systems with the
> classic `sudo`, remove the `ansible_become_exe` setting.

## The nine incidents

Every incident has a chaos script or a documented way to reproduce it, an alert or gate that detects it,
and a runbook with the diagnosis steps, the fix and the prevention.

| # | Production problem | Detected by | Fix and prevention | Runbook |
| --- | --- | --- | --- | --- |
| 1 | Bad release | Health gate, smoke tests, post-switch check | Blue-green deploy, automatic rollback, instant manual rollback | [01](runbooks/01-bad-release.md) |
| 2 | Nginx 502 Bad Gateway | `ServiceDown` (black-box probe) | Read the proxy error log, restore the upstream, deploy script verifies traffic | [02](runbooks/02-bad-gateway.md) |
| 3 | Disk fills up from runaway logs | `LogVolumeFilling`, `LogVolumeWillFillSoon` (trend) | Truncate the log, log rotation, separate log volume | [03](runbooks/03-disk-full.md) |
| 4 | Memory leak, OOM kills, restart loop | `OOMKillDetected`, worker deploy gate | Memory and swap limits, roll back automatically | [04](runbooks/04-memory-leak.md) |
| 5 | Database connection exhaustion | `HighErrorRate`, `PostgresConnectionsHigh` | PgBouncer connection pooling | [05](runbooks/05-db-connections.md) |
| 6 | TLS certificate expiry | `CertExpiringSoon`, `TLSProbeFailing` | Renewal script with rollback, cron-friendly `--if-needed` | [06](runbooks/06-tls-expiry.md) |
| 7 | Data loss (table dropped) | `HighErrorRate`, `BackupTooOld` | Verified backups, restore script, restore test | [07](runbooks/07-data-loss.md) |
| 8 | Leaked secret and vulnerable dependency | Pre-commit hook, Gitleaks, Trivy in CI | Merge blocked, nothing published, Dependabot, branch protection | [08](runbooks/08-secret-and-vulnerable-dependency.md) |
| 9 | Configuration drift | `ConfigDriftDetected` | Drift check across Terraform, Ansible and Prometheus | [09](runbooks/09-config-drift.md) |

### Results from the drills

1. **Bad release.** Two deliberately broken releases (an unhealthy app, and a healthy one with a broken database
   path) were stopped before any user traffic reached them. Rolling back a bad release takes about one second.
2. **502.** `ServiceDown` fired within about 80 seconds. `HighErrorRate` did **not**, because Nginx generates the 502, so the
   application never sees it. This is why a probe that behaves like a user is needed.
3. **Disk full.** A 55 MB log flood into a 64 MB volume reached 86%. Both the threshold alert and the
   predict-from-trend alert fired, and the fix took one command.
4. **Memory leak.** Without a swap limit the container sat at its limit for about 30 seconds before dying.
   The deploy gate caught the leaking worker release and rolled it back automatically within about 30 seconds.
5. **Connection exhaustion.** With a 20-connection limit and no pooling, **17,061 of about 18,800 requests (91%)
   failed** in 100 seconds. With PgBouncer the same load produced **no failures** (780 of 780 requests, 11 database
   connections).
6. **TLS.** A certificate with one day left raised a warning. Once expired, clients got
   `certificate has expired` while plain HTTP kept working, and the probe alert fired. The renewal script
   restores the old certificate if Nginx rejects the new one.
7. **Data loss.** After a dropped table, `/orders/1` returned 500 while `/health` still returned 200: the health check
   cannot see lost data. The restore recovered 237 orders; the 20 created after the backup were lost, which is the
   RPO. A 138 MB database backed up in 3 seconds and restored in 1 second.
8. **Secrets and dependencies.** The pre-commit hook blocked a fake token. With `--no-verify`, CI failed the pull
   request in 11 seconds. An old Django release brought **22 fixable vulnerabilities (16 HIGH, 6 CRITICAL)**;
   Trivy failed the build and the image was never pushed.
9. **Drift.** The first baseline check found real drift in my own setup. Three injected drifts (a deleted network,
   a hand-edited log-rotation file, an unreloaded monitoring config) were all detected and fixed.

### Evidence

![Grafana dashboard overview](docs/screenshots/grafana-dashboard-overview.png)

![Grafana dashboard with application logs](docs/screenshots/grafana-dashboard-logs.png)

All Prometheus targets up (Terraform, monitoring and TLS probe verified):

![Prometheus targets](docs/screenshots/prometheus-targets-all-up.png)

Incident 7, data loss: the app returns 500 while the health check still says 200, then the restore:

![Incident 7 drill](docs/screenshots/incident-07-data-loss-drill.png)

Incident 8, defense in depth: the hook blocks the commit, then CI blocks the bypass:

![Incident 8 drill](docs/screenshots/incident-08-hook-and-ci.png)

![GitHub Actions runs](docs/screenshots/github-actions-runs.png)

![Secret scan failing in CI](docs/screenshots/ci-secret-scan-failed.png)

## What went wrong while building it

The most useful part of this project was catching my own mistakes. A control only counts after it has been
seen to fire, and several of mine did not at first:

- **A chaos script that silently did nothing.** `set -o pipefail` made a log-flooding script exit after its first
  write. The disk showed 8% instead of 86%, which is how I noticed.
- **Alert rules that could never fire.** The first memory alerts relied on cAdvisor OOM and restart metrics that
  stay at zero on this Docker version. I replaced them with the kernel's own OOM-kill counter.
- **A stale configuration.** Prometheus ran an old copy of its config for hours, because `sed -i` replaces a file
  and a single-file Docker bind mount keeps pointing at the old one. It made an alert test look broken. The fix was
  to mount the whole folder, and the drift check now compares what Prometheus runs with what is on disk.
- **A load test against a page that did not exist.** The "break" returned only 404s, so nothing broke. I noticed
  because the database logs showed no errors, then re-ran it properly.
- **A scanner that did not say where.** CI printed only `leaks found: 1`. It now reports the file and line, with
  the value redacted.
- **An alert test that stopped at exactly the threshold.** Usage reached 0.80 and the rule says "above 0.80".
  I re-tested with more margin and recorded it in the runbook.

## Security notes

- **No secrets in the repository.** Passwords are generated locally into git-ignored `.env` files, certificates and
  keys are generated and git-ignored, and a pre-commit hook plus CI scan for secrets.
- **Supply chain.** In March 2026 the Trivy GitHub Action was compromised. The workflow therefore pins actions to
  full commit SHAs and runs Gitleaks and Trivy as pinned containers instead of third-party actions.
- **Least privilege in CI.** Only the last job gets permission to write packages, and images are published only
  from `main`.
- **Lab-only shortcuts**, documented in the runbooks: the TLS private key is world-readable so the container can
  read it, the application uses a database superuser, and certificates come from a local CA.

## Limitations and next steps

- Single machine, no high availability. Alert thresholds are shortened so drills finish in minutes.
- Backups sit on the same disk as the database. A real setup copies them off-site, encrypted.
- Logical dumps allow restoring only to the moment of the dump. Point-in-time recovery needs WAL archiving.
- After a restore, database IDs of lost rows are issued again, which can confuse other systems.
- The drift check and backups are run by hand here. In production they would be scheduled (cron lines are in the runbooks).
- The TLS flow uses a local CA to practise renewal. In production an ACME client such as certbot would do it.
- A scheduled scan of the full git history for secrets would complement the current tree scan.

## How this was built

I built it step by step on my own machine, committing after each working step (see the commit history), and ran
every drill myself. I used an AI assistant (Claude) for scaffolding, review and troubleshooting, and the repository
documents the places where that help had to be corrected by running the real thing.

## Cleaning up

Everything is local to this project. To remove it without touching other Docker projects:

```bash
docker compose -f monitoring/compose.yaml down -v
docker compose -f compose/compose.yaml --env-file compose/.env --profile green down -v
terraform -chdir=terraform destroy -auto-approve
```

## License

[MIT](LICENSE)
