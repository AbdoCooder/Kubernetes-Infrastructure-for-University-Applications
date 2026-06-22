# M4 – Integration Test

**Milestone:** M4 – Advanced Features (Issue #21)
**Status:** Complete
**Goal:** Verify all M4 advanced features (Ingress, TLS, Security, Storage, Monitoring) operate correctly together.

---

## Test Coverage

The integration test (`scripts/integration-test.sh`) runs 5 groups of checks:

| Section | What is tested |
|---|---|
| Prerequisites | kubectl, helm, required namespaces |
| [#17] Ingress + TLS | cert-manager, ClusterIssuers, certificates, Nginx, NetworkPolicies, HTTPS reachability |
| [#18] Security Controls | PSS labels, RBAC roles, CI ServiceAccounts, securityContext on running pods |
| [#19] Storage + Backup | StorageClass, PVC binding, StatefulSet readiness, backup PVCs, CronJobs, data persistence (pod reschedule), on-demand backup |
| [#20] Monitoring | Prometheus, Grafana, Alertmanager, Loki, Promtail, PrometheusRules, dashboard ConfigMaps, API health |
| Cross-component | In-cluster service reachability, backend health endpoints, Prometheus scraping app namespaces, Loki querying logs from apps |

---

## How to Run

### Full test suite (all sections)

```bash
bash scripts/integration-test.sh
```

### Quick mode (skip slow tests: pod reschedule, backup job, API probes)

```bash
bash scripts/integration-test.sh --quick
```

### One section only

```bash
bash scripts/integration-test.sh --section 17   # Ingress + TLS
bash scripts/integration-test.sh --section 18   # Security
bash scripts/integration-test.sh --section 19   # Storage
bash scripts/integration-test.sh --section 20   # Monitoring
bash scripts/integration-test.sh --section cross  # Integration
```

### Results

- Console: colour ✔/✘ per test
- File: `integration-test-report.txt` (appended every run)
- Exit code: `0` = all passed, `1` = one or more failures

---

## Deploy Order (before testing)

Run these scripts in order if starting from scratch:

```bash
# 1. Cluster + namespaces
bash scripts/cluster-setup.sh

# 2. Deploy all three apps
bash scripts/helm-deploy.sh

# 3. M4 #17: Ingress, TLS, NetworkPolicies
bash scripts/setup-m4.sh

# 4. M4 #18: RBAC + security
bash scripts/setup-security.sh

# 5. M4 #19: Storage + backup
bash scripts/setup-storage.sh

# 6. M4 #20: Monitoring
bash scripts/setup-monitoring.sh

# 7. Run integration test
bash scripts/integration-test.sh
```

---

## Expected Outcomes

### #17 — Ingress + TLS

| Check | Expected |
|---|---|
| cert-manager pods | 3 pods Running |
| ClusterIssuer selfsigned-bootstrap | Ready: True |
| ClusterIssuer university-ca-issuer | Ready: True |
| Certificates (library, portal, moodle) | Ready: True |
| TLS Secrets | Exist in each namespace |
| Nginx Ingress pod | Running |
| HTTPS `library.university.local` | HTTP 200/301/302 |
| HTTPS `portal.university.local` | HTTP 200/301/302 |
| HTTPS `moodle.university.local` | HTTP 200/301/302 |
| NetworkPolicies per namespace | ≥3 policies (deny-all + whitelist) |

### #18 — Security Controls

| Check | Expected |
|---|---|
| PSS enforce:baseline (all 3 ns) | Label present |
| PSS warn:restricted (all 3 ns) | Label present |
| Role app-operator (all 3 ns) | Exists |
| Role app-viewer (all 3 ns) | Exists |
| ServiceAccount ci-deployer (all 3 ns) | Exists |
| Pod runAsNonRoot | true |
| Pod automountServiceAccountToken | false |
| Container allowPrivilegeEscalation | false |

### #19 — Storage + Backup

| Check | Expected |
|---|---|
| StorageClass university-data | Exists, reclaimPolicy: Retain |
| library-db-pvc | Bound |
| student-portal-db-pvc | Bound |
| moodle-db-pvc | Bound |
| moodle-data-pvc | Bound |
| StatefulSet library-db | 1 ready replica |
| StatefulSet student-portal-db | 1 ready replica |
| StatefulSet moodle-db | 1 ready replica |
| Backup PVCs (3) | Bound |
| CronJobs (4) | Scheduled |
| Data after pod delete | Row survives pod restart |
| Manual backup job | Completes successfully |

### #20 — Monitoring

| Check | Expected |
|---|---|
| Prometheus pod | Running |
| Grafana pod | Running |
| Alertmanager pod | Running |
| Loki pod | Running |
| Promtail DaemonSet | All nodes ready |
| PrometheusRule university-app-alerts | 5 rule groups |
| Dashboard ConfigMaps (2) | Exist in monitoring ns |
| Prometheus /healthy | HTTP 200 |
| Loki /ready | HTTP 200 |

### Cross-Component

| Check | Expected |
|---|---|
| library-frontend-svc (in-cluster) | HTTP 200 |
| student-portal-frontend-svc (in-cluster) | HTTP 200 |
| moodle-svc (in-cluster) | HTTP 200 |
| library backend /health | HTTP 200 |
| student-portal backend /health | HTTP 200 |
| Prometheus active targets in app ns | ≥1 namespace |
| Loki logs queryable for library ns | status: success |

---

## Defect Register

All failures found during test runs are recorded in `DEFECTS.md`.

```bash
# View current open defects
cat DEFECTS.md

# Re-run failed sections after fixing a defect
bash scripts/integration-test.sh --section 17
```

---

## Known Defects & Workarounds

### D-001: Ingress curl tests skip if Minikube IP not exposed

**Symptom:** "Cannot determine Ingress IP — skipping HTTPS reachability tests"  
**Cause:** Minikube's LoadBalancer service has no external IP without a tunnel.  
**Fix:**
```bash
# In a separate terminal before running the test:
minikube tunnel

# Or use the node IP directly:
INGRESS_IP=$(minikube ip)
```

### D-002: Loki /ready returns 503 immediately after install

**Symptom:** "Loki API /ready → 503"  
**Cause:** Loki takes 30–60 s to initialise its BoltDB chunk store.  
**Fix:** Wait 60 s after `setup-monitoring.sh` completes, then re-run the test.

### D-003: NetworkPolicy blocks Promtail log scraping

**Symptom:** Loki query for app namespace returns no results.  
**Cause:** Promtail (in monitoring ns) needs ingress access to kubelet log path on each node. This goes through the node's kubelet port (10250), not through namespace NetworkPolicies.  
**Fix:** This does not require a NetworkPolicy change — Promtail reads logs via the node filesystem mount (`/var/log/pods`), which bypasses pod networking. If logs are still missing, check Promtail config.

---

## File Index

| File | Purpose |
|---|---|
| `scripts/integration-test.sh` | Full test suite (PASS/FAIL per check) |
| `integration-test-report.txt` | Machine-readable results (generated on run) |
| `DEFECTS.md` | Defect register with priority and owner |
| `M4_Advanced_Features.md` | #17 documentation |
| `M4_Security_Controls.md` | #18 documentation |
| `M4_Storage_Backup.md` | #19 documentation |
| `M4_Monitoring.md` | #20 documentation |
