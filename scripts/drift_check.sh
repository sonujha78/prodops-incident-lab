#!/usr/bin/env bash
# Detect configuration drift: reality no longer matches the code.
# Usage: scripts/drift_check.sh [--no-ansible]
# The Ansible check needs your sudo password (asked once, kept only in memory).
# Use --no-ansible for unattended runs such as cron.
cd "$(dirname "$0")/.."
METRICS_DIR="${METRICS_DIR:-/opt/prodops/metrics}"
PROM="${PROM_URL:-http://localhost:9091}"
tf=0; cfg=0; an=0; run_ansible=1
[ "${1:-}" = "--no-ansible" ] && run_ansible=0

echo "== 1) Terraform: do networks and volumes match terraform/main.tf? =="
terraform -chdir=terraform plan -detailed-exitcode -no-color > /tmp/tf-plan.txt 2>&1
rc=$?
case $rc in
  0) echo "   in sync" ;;
  2) tf=1; echo "   DRIFT:"; grep -E "^  # |^Plan:" /tmp/tf-plan.txt | sed 's/^/   /' ;;
  *) tf=1; echo "   ERROR: terraform failed, see /tmp/tf-plan.txt" ;;
esac

echo "== 2) Monitoring: does Prometheus run the configuration that is on disk? =="
file_jobs=$(grep -c "job_name:" monitoring/prometheus/prometheus.yml)
live_jobs=$(curl -s "$PROM/api/v1/status/config" | jq -r .data.yaml 2>/dev/null | grep -c "job_name:")
if [ "$live_jobs" = "0" ]; then
  cfg=1; echo "   ERROR: cannot read the live configuration from Prometheus"
elif [ "$file_jobs" = "$live_jobs" ]; then
  echo "   in sync ($file_jobs scrape jobs)"
else
  cfg=1; echo "   DRIFT: file has $file_jobs scrape jobs, Prometheus runs $live_jobs (edited but not reloaded?)"
fi

if [ $run_ansible -eq 1 ]; then
  echo "== 3) Ansible: does the host match ansible/site.yml? =="
  read -rsp "   sudo password for the Ansible check: " ANSIBLE_BECOME_PASS; echo
  export ANSIBLE_BECOME_PASS
  ansible-playbook -i ansible/inventory.ini ansible/site.yml --check --diff > /tmp/ansible-check.txt 2>&1
  changed=$(grep -o 'changed=[0-9]*' /tmp/ansible-check.txt | tail -1 | cut -d= -f2)
  if [ "${changed:-x}" = "0" ]; then
    echo "   in sync"
  else
    an=1; echo "   DRIFT (or error). Tasks that would change:"
    grep -E "^changed:|^fatal:|^\[ERROR\]" /tmp/ansible-check.txt | sed 's/^/   /'
    echo "   details: /tmp/ansible-check.txt"
  fi
else
  echo "== 3) Ansible: skipped (--no-ansible) =="
fi

# Publish the result for Prometheus (node_exporter textfile collector)
mkdir -p "$METRICS_DIR"
{
  echo "# HELP config_drift_detected 1 if the check found drift between code and reality"
  echo "# TYPE config_drift_detected gauge"
  echo "config_drift_detected{check=\"terraform\"} $tf"
  echo "config_drift_detected{check=\"prometheus_config\"} $cfg"
  [ $run_ansible -eq 1 ] && echo "config_drift_detected{check=\"ansible\"} $an"
  echo "# HELP config_drift_last_check_timestamp_seconds Unix time of the last drift check"
  echo "# TYPE config_drift_last_check_timestamp_seconds gauge"
  echo "config_drift_last_check_timestamp_seconds $(date +%s)"
} > "$METRICS_DIR/drift.prom.tmp"
mv "$METRICS_DIR/drift.prom.tmp" "$METRICS_DIR/drift.prom"

total=$((tf + cfg + an))
if [ $total -eq 0 ]; then echo "RESULT: no drift"; else echo "RESULT: drift found in $total check(s)"; fi
[ $total -eq 0 ]
