# Incident 9: Configuration drift

## Symptom
Nothing is visibly broken yet. Reality has quietly stopped matching the code: someone changed a setting by hand
during an outage, deleted a resource, or edited a config file without reloading the service. The problem shows up
later, as a surprise: a rebuild that behaves differently, or a change that silently disappears on the next apply.

## How to reproduce (all three at once)
    docker network rm prodops-drill-net                          # a managed resource deleted by hand
    sudo sed -i 's/rotate 7/rotate 1/' /etc/logrotate.d/prodops  # a managed file edited by hand
    # a scrape job added to monitoring/prometheus/prometheus.yml without reloading Prometheus

## How it is detected
    scripts/drift_check.sh               # asks for the sudo password for the Ansible part
    scripts/drift_check.sh --no-ansible  # unattended (cron)
1. Terraform: `terraform plan -detailed-exitcode` (exit code 2 means the real world differs from the code).
2. Prometheus: number of scrape jobs in the file on disk versus the configuration Prometheus is running.
3. Ansible: `--check --diff` shows exactly which line changed.
The result is published as the metric `config_drift_detected{check=...}`, and `ConfigDriftDetected` fires
when any check reports 1 for a minute.

## What happened in the drill (real results)
- The very first baseline check found real drift in my own setup: `/var/log/prodops` had become a tmpfs mount
  (incident 3) with different permissions than `ansible/site.yml` said. It was fixed with an Ansible apply, and
  the check then reported "no drift".
- Three injected drifts were all detected in one run: Terraform ("docker_network.drill will be created"),
  Prometheus (file has 8 scrape jobs, Prometheus runs 7), Ansible (diff: `-rotate 1`, `+rotate 7`).
- `ConfigDriftDetected` fired once per check (terraform, prometheus_config, ansible) within 90 seconds.
- After the fixes the check reported "no drift" and the alerts cleared.

## Fix: decide the direction first
Drift has two possible resolutions, and which one is right depends on who was correct:
- The code is right: restore reality. `terraform apply`, `ansible-playbook ...`, `git checkout -- <file>`.
- The manual change was right: update the code so it survives the next apply, then commit it.
Never leave drift undecided: the next apply will silently undo, or silently keep, someone's emergency fix.

## Lessons learned
- The stale Prometheus configuration from incident 6 was drift too: the file said one thing, the running
  service did another. Check 2 detects exactly that class of problem.
- The check found drift in my own setup before I had injected anything. Code and reality diverge easily,
  even for one person on one machine.
- Ansible's become password: the check passes it through an environment variable that exists only for that
  process, so it is never written to disk or shown in the process list.

## Prevention
- Make changes in code (Terraform, Ansible, Compose), then apply. Treat manual changes as temporary.
- Schedule the check. Hourly, unattended (Terraform and Prometheus parts):
      0 * * * * cd ~/prodops-incident-lab && scripts/drift_check.sh --no-ansible >> /var/log/prodops/drift.log 2>&1
  Run the Ansible part by hand, for example weekly.
- Alert when drift is found (`ConfigDriftDetected`).

## Known gaps
- Resources that exist but are not in the code (for example a container created by hand) are invisible to
  Terraform's plan. Finding them needs an inventory comparison.
- If the scheduled check stops running, the metric goes stale and nothing alerts. The metric
  `config_drift_last_check_timestamp_seconds` is published so a "check is overdue" alert can be added.
- The Ansible part prints "changed: [localhost]" without the task name. The full diff is in `/tmp/ansible-check.txt`.
- The check covers Terraform, Ansible and Prometheus. Compose files and Nginx configuration are not compared with
  what the running containers use.
