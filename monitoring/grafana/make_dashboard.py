"""Generates the ProdOps dashboard JSON (kept as code so it is reviewable)."""
import json

PROM = {"type": "prometheus", "uid": "prom"}
LOKI = {"type": "loki", "uid": "loki"}
panels, pid = [], 0


def panel(title, kind, expr, x, y, w=12, h=8, unit=None, legend="", ds=PROM):
    global pid
    pid += 1
    p = {"id": pid, "title": title, "type": kind, "datasource": ds,
         "gridPos": {"x": x, "y": y, "w": w, "h": h},
         "targets": [{"refId": "A", "expr": expr, "legendFormat": legend, "datasource": ds}]}
    if unit:
        p["fieldConfig"] = {"defaults": {"unit": unit}, "overrides": []}
    if kind == "logs":
        p["options"] = {"showTime": True, "wrapLogMessage": True, "sortOrder": "Descending"}
    panels.append(p)


panel("Service up (probe through Nginx)", "stat", 'probe_success{job="blackbox-api"}', 0, 0, 6, 4)
panel("Probe latency", "timeseries", 'probe_duration_seconds{job="blackbox-api"}', 6, 0, 9, 8, "s")
panel("5xx error rate %", "timeseries",
      '(100 * sum(rate(http_requests_total{status=~"5.."}[1m])) / sum(rate(http_requests_total[1m]))) or vector(0)',
      15, 0, 9, 8, "percent")
panel("Requests per second by status", "timeseries",
      "sum by (status) (rate(http_requests_total[1m]))", 0, 8, 12, 8, "reqps", "{{status}}")
panel("Container memory", "timeseries", 'container_memory_usage_bytes{name=~"prodops-.+"}',
      12, 8, 12, 8, "bytes", "{{name}}")
panel("Root disk used %", "timeseries",
      '100 - 100 * node_filesystem_avail_bytes{mountpoint="/",fstype!~"tmpfs|overlay"} '
      '/ node_filesystem_size_bytes{mountpoint="/",fstype!~"tmpfs|overlay"}', 0, 16, 12, 8, "percent")
panel("Host memory available %", "timeseries",
      "100 * node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes", 12, 16, 12, 8, "percent")
panel("Application logs", "logs", '{job="docker"}', 0, 24, 24, 10, ds=LOKI)

dash = {"uid": "prodops-overview", "title": "ProdOps Overview", "schemaVersion": 39,
        "version": 1, "refresh": "10s", "time": {"from": "now-30m", "to": "now"},
        "panels": panels}
with open("grafana/dashboards/prodops-overview.json", "w") as f:
    json.dump(dash, f, indent=2)
print("dashboard written")
