# M4 – Advanced Features

**Project:** Kubernetes Infrastructure for University Applications  
**Milestone:** M4 – Advanced Features  
**Team:** Abdo · Ridha · Member 3  
**Status:** Complete  

---

## Overview

Milestone 4 hardened the university Kubernetes platform with production-grade capabilities
that go beyond simply running workloads. The five tasks in this milestone added:

- Secure HTTPS access through a managed Ingress controller and self-signed TLS
- Network isolation between application namespaces
- Least-privilege RBAC and container security hardening
- Persistent storage with a proven backup and restore pipeline
- Full observability — metrics dashboards and log aggregation
- An automated integration test that validates all features together

Each task built on the previous ones. By the end, a single test script verifies that
Ingress, TLS, security controls, databases, backups, and monitoring all operate correctly
as a unified system.

---

## Task #17 — Ingress, TLS, and Restrictive NetworkPolicies

**Goal:** Expose all three university applications over HTTPS with namespace isolation.

### What was built

**Nginx Ingress Controller** (Minikube addon) routes external HTTPS traffic to the
correct application. Three Ingress resources define the routing rules:

| Application | HTTPS URL | Backend |
|---|---|---|
| Library | `https://library.university.local` | `library-frontend-svc:80` |
| Student Portal | `https://portal.university.local` | `student-portal-frontend-svc:80` |
| Moodle | `https://moodle.university.local` | `moodle-svc:8080` |

**TLS with cert-manager** provides valid HTTPS certificates without a public domain.
A three-step certificate chain was created:

```
selfsigned-bootstrap (ClusterIssuer)
  └─▶ university-ca (self-signed root CA, isCA=true)
        └─▶ university-ca-issuer (ClusterIssuer)
              ├─▶ library-tls       (Certificate in library ns)
              ├─▶ student-portal-tls (Certificate in student-portal ns)
              └─▶ moodle-tls        (Certificate in moodle ns)
```

Certificates are valid for 1 year and auto-renew 30 days before expiry. Browsers
can trust the HTTPS connection by importing `university-ca.crt` as a local root CA.

**Restrictive NetworkPolicies** enforce a default-deny posture on every namespace.
Traffic is only allowed through explicitly whitelisted paths:

```
Internet ──▶ Ingress ──▶ frontend ──▶ backend ──▶ database
                                         │
                                         └──▶ kube-dns (UDP 53)
```

Everything else — cross-namespace traffic, direct database access, outbound internet
from pods — is blocked. Each namespace has six policies: one deny-all, one DNS allowance,
and four path-specific whitelists (frontend-in, frontend-egress, backend-in, backend-egress).

### Key files

| File | What it does |
|---|---|
| `manifests/cert-manager/cluster-issuer.yaml` | Self-signed bootstrap + CA ClusterIssuers |
| `manifests/cert-manager/certificates.yaml` | Per-app TLS Certificate objects |
| `manifests/ingress/library-ingress.yaml` | Library HTTPS Ingress |
| `manifests/ingress/student-portal-ingress.yaml` | Student Portal HTTPS Ingress |
| `manifests/ingress/moodle-ingress.yaml` | Moodle HTTPS Ingress |
| `manifests/*/network-policy.yaml` | Restrictive NetworkPolicies (all 3 ns) |
| `helm-charts/*/templates/ingress.yaml` | Helm Ingress templates |
| `scripts/setup-m4.sh` | One-command deployment |

> Full documentation: `M4_Advanced_Features.md` (this section) and individual Ingress/cert-manager manifests.

---

## Task #18 — RBAC and Security Controls

**Goal:** Harden the cluster security posture with least-privilege access, secure pod
specifications, and pre-push vulnerability scanning.

### What was built

**RBAC roles** implement the principle of least privilege across all three namespaces.
Five distinct levels of access are defined:

| Role | Who | What they can do |
|---|---|---|
| `cluster-admin` (cluster) | team-abdo, team-ridha | Full cluster access |
| `view` (cluster) | team-member3 | Read-only across all namespaces |
| `app-operator` (per ns) | team-abdo, team-ridha | Manage deployments, exec into pods — no secrets or policies |
| `app-viewer` (per ns) | team-member3 | Read pods, logs, services, ingresses |
| `ci-deployer` (per ns) | CI pipeline ServiceAccount | Patch deployments only (image tag updates) |

The `ci-deployer` ServiceAccount is the minimum footprint needed for a CI/CD pipeline
to trigger a rolling update. It cannot read secrets, modify policies, or access other
namespaces.

**Pod Security Standards (PSA)** are enforced at the namespace level using Kubernetes
built-in labels:

- `enforce: baseline` — blocks pods that use privileged mode, hostPID, hostNetwork, or
  dangerous capabilities. This level was chosen because our containers run as non-root
  UIDs (nginx: 101, www-data: 33, postgres/mariadb: 999) — all compatible with `baseline`.
- `warn: restricted` — warns about any drift toward less-secure specs without blocking.
- `audit: restricted` — logs restricted-level violations to the audit log for review.

**Container securityContext** was added to every Helm-managed container:

```yaml
# Applied at the pod level
securityContext:
  runAsNonRoot: true
  runAsUser: <uid>      # 101=nginx, 33=www-data, 999=postgres/mariadb
  fsGroup: <gid>        # ensures PVC directories are group-writable by the app user
  
# Applied at the container level  
securityContext:
  allowPrivilegeEscalation: false
  capabilities:
    drop: [ALL]           # no Linux capabilities (can't bind ports <1024, no raw sockets)
  seccompProfile:
    type: RuntimeDefault  # syscall filter via containerd default profile
    
# Applied at the pod spec level
automountServiceAccountToken: false  # prevents pods from talking to the Kubernetes API
```

**Image vulnerability scanning** with Trivy checks all five Docker images for HIGH
and CRITICAL CVEs before they are pushed to Docker Hub. The scanner fails if any
fixable vulnerability is found, which forces a rebuild with patched dependencies.

```bash
bash scripts/scan-images.sh                # scan all 5 images
bash scripts/scan-images.sh --fix-only     # show only patchable CVEs
```

### Key files

| File | What it does |
|---|---|
| `manifests/rbac/app-roles.yaml` | app-operator + app-viewer Roles and RoleBindings |
| `manifests/rbac/ci-deployer.yaml` | CI ServiceAccount + token + minimal Role |
| `manifests/*/namespace.yaml` | PSS labels on all 3 namespaces |
| `helm-charts/*/templates/*.yaml` | securityContext on all container specs |
| `scripts/scan-images.sh` | Trivy scanner with HIGH,CRITICAL threshold |
| `scripts/setup-security.sh` | One-command: apply PSS labels + RBAC |

> Full documentation: [`M4_Security_Controls.md`](M4_Security_Controls.md)

---

## Task #19 — Persistent Storage and Backup Strategy

**Goal:** Guarantee that database data survives pod rescheduling, and that a full
backup-and-restore pipeline is in place.

### What was built

**StorageClass `university-data`** makes storage configuration explicit and safe.
The key property is `reclaimPolicy: Retain` — if a PVC is accidentally deleted,
the underlying data volume is kept until an operator manually removes it.

```
Standard (default)       university-data (ours)
─────────────────────    ────────────────────────────────
reclaimPolicy: Delete    reclaimPolicy: Retain   ← data survives PVC deletion
volumeBinding: WaitFor   volumeBinding: Immediate
allowExpansion: false    allowExpansion: true    ← PVCs can be resized online
```

**StatefulSets replaced Deployments** for all three databases. A `Deployment` with
`strategy: Recreate` was the original approach — it works, but gives no ordering
guarantees and no stable pod identity. `StatefulSet` adds:

- Stable pod DNS: `library-db-0.library-db-headless.library.svc.cluster.local`
- Ordered shutdown (pod-1 terminates before pod-0)
- Ordered rolling updates
- `volumeClaimTemplates` — the StatefulSet automatically provisions and owns its PVC,
  preventing accidental deletion through a Helm uninstall

A headless Service was added alongside the existing ClusterIP Service for each database.
The headless Service enables direct pod-level DNS resolution, which is required by the
StatefulSet.

**Backup CronJobs** run nightly in each namespace and write compressed dumps to
dedicated backup PVCs (using the `university-data` StorageClass):

| CronJob | Namespace | Schedule | Tool | Output |
|---|---|---|---|---|
| `library-db-backup` | library | 02:00 UTC | `pg_dump` | `library-YYYYMMDD-HHMMSS.sql.gz` |
| `student-portal-db-backup` | student-portal | 02:15 UTC | `pg_dump` | `student-portal-YYYYMMDD-HHMMSS.sql.gz` |
| `moodle-db-backup` | moodle | 02:30 UTC | `mysqldump` | `moodle-db-YYYYMMDD-HHMMSS.sql.gz` |
| `moodle-data-backup` | moodle | 03:00 UTC | `tar -czf` | `moodle-data-YYYYMMDD-HHMMSS.tar.gz` |

Schedules are staggered by 15–30 minutes to avoid I/O contention. Each job keeps
the 7 most recent dumps and deletes older ones automatically.

**Manual backup and restore** are available at any time:

```bash
# Trigger immediate backup for all apps
bash scripts/backup-now.sh

# List available backup files
bash scripts/restore-db.sh --app library --list

# Restore from a named dump (prompts for confirmation)
bash scripts/restore-db.sh --app library --file library-20240101-020000.sql.gz
```

**Data persistence was verified** by the integration test: it writes a unique marker
row to the library database, deletes the pod, waits for the StatefulSet to recreate it
(reattaching the same PVC), and confirms the row is still present.

### Key files

| File | What it does |
|---|---|
| `manifests/storage/storageclass.yaml` | `university-data` StorageClass with Retain |
| `manifests/*/pvc.yaml` | PVCs updated to use `university-data` |
| `manifests/*/postgres.yaml` | PostgreSQL StatefulSet + headless + ClusterIP Service |
| `manifests/moodle/mariadb.yaml` | MariaDB StatefulSet + headless + ClusterIP Service |
| `manifests/backup/backup-pvcs.yaml` | Backup PVCs (10 Gi library/portal, 20 Gi moodle) |
| `manifests/backup/library-backup.yaml` | Daily pg_dump CronJob |
| `manifests/backup/student-portal-backup.yaml` | Daily pg_dump CronJob |
| `manifests/backup/moodle-backup.yaml` | Daily mysqldump + tar CronJobs |
| `helm-charts/*/templates/postgres.yaml` | StatefulSet with `volumeClaimTemplates` |
| `helm-charts/moodle/templates/mariadb.yaml` | StatefulSet with `volumeClaimTemplates` |
| `scripts/setup-storage.sh` | One-command: StorageClass + PVCs + StatefulSets + CronJobs |
| `scripts/backup-now.sh` | Trigger immediate backup |
| `scripts/restore-db.sh` | Restore from a named dump file |

> Full documentation: [`M4_Storage_Backup.md`](M4_Storage_Backup.md)

---

## Task #20 — Monitoring and Logging

**Goal:** Provide full observability — metrics, alerting, and log aggregation — for the
cluster and all three university applications.

### What was built

Two Helm chart stacks were deployed into the `monitoring` namespace:

```
kube-prometheus-stack          loki-stack
──────────────────────         ──────────
Prometheus    (metrics)        Loki       (log storage)
Grafana       (dashboards)     Promtail   (log scraper DaemonSet)
Alertmanager  (alert routing)
node-exporter (host metrics)
kube-state-metrics (k8s state)
```

Prometheus collects metrics from: Kubernetes control plane components, node hardware
(CPU, memory, disk, network), Kubernetes object state (pod counts, replica sets,
StatefulSet readiness), and application pods via `ServiceMonitor` CRs.

Loki collects all pod logs across the cluster. Promtail runs as a DaemonSet — one pod
per cluster node — reading `/var/log/pods` directly from the node filesystem, so no
application changes are needed to enable logging.

Both metrics and logs are visible in **Grafana**, the single UI for all observability:

| Dashboard | What it shows |
|---|---|
| University Platform – Overview | Pod status, restart counts, DB StatefulSet health, PVC usage %, CPU/memory time series, active alerts, network I/O |
| University Platform – Logs | Error log stream, error rate graph, full log tail — filterable by namespace |

Community dashboards (import by ID in Grafana):
- `1860` — Node Exporter Full (host hardware)
- `7249` — Kubernetes Cluster Overview
- `6781` — Kubernetes Pod Resources

**10 alerting rules** fire on meaningful conditions in the `library`, `student-portal`,
and `moodle` namespaces:

| Alert | Severity | Fires when |
|---|---|---|
| `UniversityPodCrashLooping` | critical | Container restarts >3× in 5 min |
| `UniversityPodNotReady` | warning | Pod not ready for >5 min |
| `UniversityDeploymentUnavailable` | warning | Unavailable replicas for >5 min |
| `UniversityDatabaseDown` | critical | DB StatefulSet has 0 ready replicas for >2 min |
| `UniversityStatefulSetRollingUpdateStuck` | warning | Update not complete after 15 min |
| `UniversityPVCNearFull` | warning | PVC >80% full |
| `UniversityPVCCriticallyFull` | critical | PVC >95% full |
| `UniversityHighMemoryUsage` | warning | Container using >90% of its memory limit |
| `UniversityHighCPUThrottle` | warning | Container throttled >25% for 10 min |
| `UniversityBackupJobFailed` | warning | A backup CronJob did not complete |

**Access the UIs:**

```bash
# Grafana (metrics + logs in one place)
kubectl port-forward svc/kube-prometheus-stack-grafana 3000:80 -n monitoring
# → http://localhost:3000   admin / University@Grafana2025

# Prometheus (raw metric queries)
kubectl port-forward svc/kube-prometheus-stack-prometheus 9090:9090 -n monitoring
# → http://localhost:9090

# Alertmanager (active alerts)
kubectl port-forward svc/kube-prometheus-stack-alertmanager 9093:9093 -n monitoring
# → http://localhost:9093
```

### Key files

| File | What it does |
|---|---|
| `manifests/monitoring/namespace.yaml` | `monitoring` namespace with PSS labels |
| `manifests/monitoring/alerting-rules.yaml` | `PrometheusRule` CR with 10 university alerts |
| `manifests/monitoring/grafana-dashboards.yaml` | Overview + Logs dashboards as ConfigMaps |
| `manifests/monitoring/service-monitors.yaml` | `ServiceMonitor` CRs for app backends |
| `monitoring/kube-prometheus-stack-values.yaml` | Helm values: Prometheus + Grafana config |
| `monitoring/loki-stack-values.yaml` | Helm values: Loki + Promtail config |
| `scripts/setup-monitoring.sh` | One-command deployment |

> Full documentation: [`M4_Monitoring.md`](M4_Monitoring.md)

---

## Task #21 — Full Integration Test

**Goal:** Verify that all M4 advanced features operate correctly as a unified system.

### What was built

A single shell script (`scripts/integration-test.sh`) runs automated checks across
all five task areas and reports PASS/FAIL for each. The script tests the complete
feature stack end-to-end — not just whether individual components exist, but whether
they actually work together.

**Test structure:**

```
Section          Checks
─────────────────────────────────────────────────────────────────────
Prerequisites    kubectl, helm, required namespaces exist
#17 Ingress+TLS  cert-manager pods, ClusterIssuers, certificates, TLS
                 secrets, Nginx, Ingress resources, NetworkPolicies,
                 HTTPS reachability via curl for all 3 apps
#18 Security     PSS labels, RBAC roles, CI ServiceAccounts,
                 runAsNonRoot, allowPrivilegeEscalation, automountSAT
#19 Storage      StorageClass, PVC binding, StatefulSet readiness,
                 backup PVCs, CronJobs, data persistence pod-reschedule
                 test, on-demand backup job execution
#20 Monitoring   Prometheus, Grafana, Alertmanager, Loki, Promtail,
                 PrometheusRule, dashboard ConfigMaps, /healthy API
Cross-component  In-cluster service reachability, backend /health
                 endpoints, Prometheus scraping app namespaces,
                 Loki log queries for app namespaces
─────────────────────────────────────────────────────────────────────
```

**Data persistence test (inside #19):** The script writes a uniquely-timestamped
marker row into the library PostgreSQL database, then deletes the `library-db-0` pod.
The StatefulSet recreates the pod and reattaches the same PVC. The script then queries
for the marker row and fails if it is not found — proving that data survives a pod
reschedule.

**Running the test:**

```bash
# Full test (all sections, includes pod-reschedule and backup job tests)
bash scripts/integration-test.sh

# Quick mode (skips slow tests — good for CI or repeated checks)
bash scripts/integration-test.sh --quick

# One section at a time (useful after fixing a specific defect)
bash scripts/integration-test.sh --section 17
bash scripts/integration-test.sh --section 19
bash scripts/integration-test.sh --section cross
```

The script exits with code `0` if all checks pass, `1` if any fail. Results are also
written to `integration-test-report.txt` for review and sharing with the team.

Defects found during testing are tracked in `DEFECTS.md` with severity (P1–P4), root
cause, fix, and owner. Two known issues are pre-documented:

- **D-001:** HTTPS curl tests are skipped if `minikube tunnel` is not running  
  Fix: run `minikube tunnel` in a separate terminal before running the test.
- **D-002:** Loki `/ready` returns 503 for ~60 s after first install  
  Fix: wait 60 s after `setup-monitoring.sh` completes, then re-run.

### Key files

| File | What it does |
|---|---|
| `scripts/integration-test.sh` | Full automated test suite |
| `integration-test-report.txt` | Machine-readable results (generated each run) |
| `DEFECTS.md` | Defect register with severity, root cause, and fix |

> Full documentation: [`M4_Integration_Test.md`](M4_Integration_Test.md)

---

## How Everything Connects

The five tasks are designed as layers, each depending on the previous:

```
#17 Ingress + TLS + NetworkPolicy
  └─ secures the perimeter and isolates namespaces
  
#18 RBAC + PSS + securityContext
  └─ controls who can act inside the cluster and hardens what pods can do
  
#19 StatefulSets + StorageClass + Backup
  └─ makes data durable and recoverable
  
#20 Prometheus + Loki + Grafana + Alerting
  └─ makes the system observable — problems surface before users notice
  
#21 Integration Test
  └─ validates that all four layers work together and detects regressions
```

A defect in any layer is immediately visible in the integration test, which can be
re-run after every change to confirm the fix did not break anything else.

---

## Deploy All of M4

To stand up everything from scratch after the cluster and apps are running:

```bash
# #17 — Ingress, TLS, NetworkPolicies
bash scripts/setup-m4.sh

# #18 — RBAC + security hardening
bash scripts/setup-security.sh

# #19 — Storage + StatefulSets + backup CronJobs
bash scripts/setup-storage.sh

# #20 — Prometheus + Grafana + Loki
bash scripts/setup-monitoring.sh

# #21 — Integration test
bash scripts/integration-test.sh
```

---

## Reference: All M4 Files

### Scripts

| Script | Purpose |
|---|---|
| `scripts/setup-m4.sh` | #17: Ingress + cert-manager + NetworkPolicies |
| `scripts/setup-security.sh` | #18: PSS labels + RBAC |
| `scripts/scan-images.sh` | #18: Trivy vulnerability scan |
| `scripts/setup-storage.sh` | #19: StorageClass + PVCs + StatefulSets + CronJobs |
| `scripts/backup-now.sh` | #19: Trigger on-demand backup |
| `scripts/restore-db.sh` | #19: Restore from a dump file |
| `scripts/setup-monitoring.sh` | #20: Deploy monitoring stack |
| `scripts/integration-test.sh` | #21: Full integration test |

### Manifests

| Path | Purpose |
|---|---|
| `manifests/cert-manager/` | ClusterIssuers + TLS Certificate objects |
| `manifests/ingress/` | Per-app Ingress resources |
| `manifests/*/network-policy.yaml` | Default-deny + whitelisted NetworkPolicies |
| `manifests/rbac/` | RBAC Roles, RoleBindings, CI ServiceAccounts |
| `manifests/storage/storageclass.yaml` | `university-data` StorageClass |
| `manifests/backup/` | Backup PVCs + backup CronJobs |
| `manifests/monitoring/` | Namespace + alerting rules + dashboards + ServiceMonitors |

### Helm chart additions

| File | Purpose |
|---|---|
| `helm-charts/*/templates/ingress.yaml` | Ingress resources (controlled by `ingress.enabled`) |
| `helm-charts/*/templates/networkpolicy.yaml` | Updated NetworkPolicies with egress rules |
| `helm-charts/*/templates/postgres.yaml` | PostgreSQL StatefulSet with `volumeClaimTemplates` |
| `helm-charts/moodle/templates/mariadb.yaml` | MariaDB StatefulSet with `volumeClaimTemplates` |
| `monitoring/kube-prometheus-stack-values.yaml` | Prometheus + Grafana Helm values |
| `monitoring/loki-stack-values.yaml` | Loki + Promtail Helm values |

### Documentation

| Doc | Covers |
|---|---|
| `M4_Advanced_Features.md` | This file — full M4 overview |
| `M4_Security_Controls.md` | #18 detailed reference |
| `M4_Storage_Backup.md` | #19 detailed reference |
| `M4_Monitoring.md` | #20 detailed reference |
| `M4_Integration_Test.md` | #21 detailed reference |
| `DEFECTS.md` | Defect register |
