# M4 – Monitoring & Logging

**Milestone:** M4 – Advanced Features (Issue #20)
**Status:** Complete
**Goal:** Provide full observability — metrics, alerts, and logs — for the university cluster and all three applications.

---

## Architecture

```
┌─────────────────────────── monitoring namespace ────────────────────────────┐
│                                                                              │
│  ┌─────────────────┐   scrapes   ┌──────────────┐   visualizes   ┌────────┐│
│  │  node-exporter  │────────────▶│              │───────────────▶│        ││
│  │ kube-state-mets │────────────▶│  Prometheus  │                │Grafana ││
│  │  app backends   │────────────▶│              │◀── query ──────│        ││
│  └─────────────────┘             └──────────────┘                │        ││
│                                                                   │        ││
│  ┌──────────────┐  push logs  ┌──────────────┐  query           │        ││
│  │   Promtail   │────────────▶│     Loki     │◀────────────────▶│        ││
│  │  (DaemonSet) │             │  (log store) │                   └────────┘│
│  └──────────────┘             └──────────────┘                             │
│                                                                              │
│  ┌────────────────────────────────────┐                                     │
│  │  Alertmanager  (fires on rules)    │                                     │
│  └────────────────────────────────────┘                                     │
└──────────────────────────────────────────────────────────────────────────────┘
```

### Component map

| Component | Helm Chart | Purpose |
|---|---|---|
| Prometheus | `kube-prometheus-stack` | Metrics collection + storage (15d retention) |
| Grafana | `kube-prometheus-stack` | Dashboards + alert UI |
| Alertmanager | `kube-prometheus-stack` | Alert routing + deduplication |
| node-exporter | `kube-prometheus-stack` | Node CPU/memory/disk metrics |
| kube-state-metrics | `kube-prometheus-stack` | Kubernetes object state metrics |
| Loki | `loki-stack` | Log aggregation + querying |
| Promtail | `loki-stack` | Log scraper DaemonSet (reads pod logs) |

---

## Deploy

```bash
bash scripts/setup-monitoring.sh
```

This runs in order:
1. Creates `monitoring` namespace with PSS labels
2. Adds `prometheus-community` and `grafana` Helm repos
3. Installs `kube-prometheus-stack` v65.5.1 (Prometheus + Grafana + Alertmanager)
4. Installs `loki-stack` v2.10.2 (Loki + Promtail)
5. Applies university alerting rules, dashboards, and service monitors

---

## Accessing the UIs

### Grafana (dashboards + logs)
```bash
kubectl port-forward svc/kube-prometheus-stack-grafana 3000:80 -n monitoring
```
→ http://localhost:3000  
Username: `admin`  Password: `University@Grafana2025`

### Prometheus (raw metrics + rule evaluation)
```bash
kubectl port-forward svc/kube-prometheus-stack-prometheus 9090:9090 -n monitoring
```
→ http://localhost:9090

### Alertmanager (active alerts)
```bash
kubectl port-forward svc/kube-prometheus-stack-alertmanager 9093:9093 -n monitoring
```
→ http://localhost:9093

---

## Grafana Dashboards

### Built-in (auto-loaded)

| Dashboard | UID | What it shows |
|---|---|---|
| University Platform – Overview | `university-overview` | Pod status, restarts, DB health, PVC usage, CPU/memory time series, active alerts, network I/O |
| University Platform – Logs | `university-logs` | Error log stream, error rate graph, full log tail — filterable by namespace |

### Community dashboards (import by ID)

In Grafana → Dashboards → Import → enter the ID:

| ID | Dashboard |
|---|---|
| 1860 | Node Exporter Full (host CPU, memory, disk, network) |
| 7249 | Kubernetes Cluster Overview |
| 6781 | Kubernetes Pod Resources |
| 13639 | Loki log metrics |

---

## Alerting Rules

All rules live in `manifests/monitoring/alerting-rules.yaml` under the `PrometheusRule` CR.

### Rule groups

| Group | Alert | Severity | Trigger |
|---|---|---|---|
| `university.pods` | `UniversityPodCrashLooping` | critical | >3 restarts in 5 min |
| `university.pods` | `UniversityPodNotReady` | warning | not ready for 5 min |
| `university.pods` | `UniversityDeploymentUnavailable` | warning | unavailable replica 5 min |
| `university.databases` | `UniversityDatabaseDown` | critical | StatefulSet 0 ready replicas 2 min |
| `university.databases` | `UniversityStatefulSetRollingUpdateStuck` | warning | update pending 15 min |
| `university.storage` | `UniversityPVCNearFull` | warning | PVC >80% full |
| `university.storage` | `UniversityPVCCriticallyFull` | critical | PVC >95% full |
| `university.resources` | `UniversityHighMemoryUsage` | warning | container >90% mem limit |
| `university.resources` | `UniversityHighCPUThrottle` | warning | throttled >25% for 10 min |
| `university.backup` | `UniversityBackupJobFailed` | warning | backup CronJob failed |

All alerts carry `team: university` and `namespace` labels for routing.

### Checking active alerts

```bash
# In Prometheus
kubectl exec -n monitoring deployment/kube-prometheus-stack-prometheus \
  -- wget -qO- 'http://localhost:9090/api/v1/alerts' | jq '.data.alerts[] | {state, name: .labels.alertname}'

# In Alertmanager UI: http://localhost:9093
```

---

## Querying Logs

### In Grafana (Explore tab → Loki data source)

```logql
# All errors in the library namespace
{namespace="library"} |= "error"

# Django 500 errors in student-portal
{namespace="student-portal", container="backend"} |= "500"

# Moodle PHP errors
{namespace="moodle"} |= "PHP Fatal"

# Database connection failures
{namespace=~"library|student-portal"} |= "could not connect"

# All logs for a specific pod
{pod="library-backend-xxx"}

# Log rate (errors per minute)
sum(rate({namespace="library"} |= "error" [1m]))
```

### Via CLI

```bash
# Install logcli (Loki CLI)
kubectl run logcli --image=grafana/logcli:latest --restart=Never -it --rm \
  --env LOKI_ADDR=http://loki-stack.monitoring:3100 -- \
  logcli query '{namespace="library"}' --since=1h --limit=50
```

---

## Querying Metrics

### Useful PromQL queries

```promql
# CPU usage per namespace
sum by (namespace) (rate(container_cpu_usage_seconds_total{namespace=~"library|student-portal|moodle"}[5m]))

# Memory usage per pod
sum by (pod, namespace) (container_memory_working_set_bytes{namespace=~"library|student-portal|moodle", container!=""})

# PVC usage percentage
(kubelet_volume_stats_used_bytes{namespace=~"library|student-portal|moodle"} / kubelet_volume_stats_capacity_bytes{namespace=~"library|student-portal|moodle"}) * 100

# Pod restart rate
sum by (pod) (rate(kube_pod_container_status_restarts_total{namespace=~"library|student-portal|moodle"}[10m]))

# StatefulSet readiness
kube_statefulset_status_replicas_ready{namespace=~"library|student-portal|moodle"}

# Number of running pods per namespace
count by (namespace) (kube_pod_status_phase{namespace=~"library|student-portal|moodle", phase="Running"})
```

---

## Persistence

All monitoring data uses the `university-data` StorageClass (Retain reclaim policy):

| Component | PVC Size | Retention |
|---|---|---|
| Prometheus | 10 Gi | 15 days |
| Grafana | 5 Gi | — |
| Alertmanager | 2 Gi | — |
| Loki | 10 Gi | 14 days |

---

## File Index

| File | Purpose |
|---|---|
| `manifests/monitoring/namespace.yaml` | `monitoring` namespace with PSS labels |
| `manifests/monitoring/alerting-rules.yaml` | `PrometheusRule` CR with 10 university-specific alerts |
| `manifests/monitoring/grafana-dashboards.yaml` | Overview + Logs dashboards as Grafana ConfigMaps |
| `manifests/monitoring/service-monitors.yaml` | `ServiceMonitor` CRs for app backends |
| `monitoring/kube-prometheus-stack-values.yaml` | Helm values: Prometheus + Grafana + Alertmanager |
| `monitoring/loki-stack-values.yaml` | Helm values: Loki + Promtail |
| `scripts/setup-monitoring.sh` | One-command deployment |
