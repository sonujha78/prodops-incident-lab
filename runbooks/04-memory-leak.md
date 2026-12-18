# Incident 4: Memory leak, OOM kills and restart loop

## Symptom
Background jobs stop or run slowly, a container restarts again and again, orders stay "pending".
The API looks healthy the whole time, because only the worker is broken.

## How to reproduce
    scripts/chaos/bad_release.sh leak      # worker keeps 4 MB per loop and never frees it
    scripts/deploy.sh prodops-app:bad-leak

## What we found while building this (real findings, not theory)
1. Without a swap limit the container sat at its memory limit for ~30 seconds, thrashing in swap,
   before it died. Fix: `memswap_limit` equal to `mem_limit`, so the kill is immediate.
2. cAdvisor's `container_oom_events_total` and `container_start_time_seconds` showed nothing on
   this Docker version, so the first alert rules never fired. Fix: alert on the kernel's own
   counter (`node_vmstat_oom_kill`) and on memory close to the limit.
3. The deploy gates only tested the API. A broken worker passed every check. Fix: a worker gate.

## How it is detected
- `OOMKillDetected` (critical): the kernel OOM-kill counter increased in the last 5 minutes.
- `ContainerMemoryNearLimit` (warning): a container used more than 90% of its limit.
- The deploy itself: `scripts/deploy.sh` runs an end-to-end test order, then watches the worker for
  45 seconds. Any restart rolls back traffic and the worker image automatically.

## Diagnosis (in this order)
1. Which container: `docker ps -a` and `docker inspect -f '{{.State.Status}} {{.RestartCount}}' <name>`
2. Memory trend: Grafana "Container memory" panel, a sawtooth shape means grow, get killed, restart.
3. Confirm the kill: `docker inspect -f '{{.State.OOMKilled}}' <name>` or `sudo dmesg | grep -i oom`
4. Which release started it: `grep WORKER_IMAGE compose/.env` and compare with the deploy time.

## Fix
    scripts/rollback.sh                    # back to the previous version, then fix the code

## Limits of this approach
The 45-second watch only catches fast leaks. A leak that takes hours passes the gate. For that,
rely on `ContainerMemoryNearLimit` and add a trend alert (`predict_linear`) on memory.

## Prevention
- Always set `mem_limit`, and set `memswap_limit` to the same value.
- Test every component in the deploy gate, not only the one users see.
- Alert on the kernel signal, and prove each alert fires by breaking things on purpose.
