# Defect Register

**Sprints:** M4 Advanced Features · M5 Chaos · M6 Load Testing · M7 Node Failure  
**Last updated:** 2026-06-22  
**Tester:** team-ridha

---

## How to use this file

Run any test suite to surface failures, then record them here:

```bash
bash scripts/integration-test.sh 2>&1 | tee integration-test-output.txt
bash scripts/chaos-test.sh        2>&1 | tee chaos-test-output.txt
bash scripts/load-test.sh         2>&1 | tee load-test-output.txt
bash scripts/node-failure-test.sh 2>&1 | tee node-failure-output.txt
```

For each FAIL result add a row below with priority and owner.

---

## Severity Key

| Severity | Meaning | Must fix before? |
|---|---|---|
| P1 – Critical | Data loss, security breach, or complete service down | Before any demo |
| P2 – High | Feature broken or integration gap | Before milestone sign-off |
| P3 – Medium | Degraded behaviour, missing alert, timing risk | Next sprint |
| P4 – Low | Cosmetic / documentation gap | Backlog |

---

## Open Defects

| ID | P | Sprint | Section | Description | Root Cause | Workaround | Owner |
|----|---|--------|---------|-------------|------------|------------|-------|
| D-001 | P3 | M4 | #17 Ingress | In-cluster HTTPS curl tests skip when Minikube LoadBalancer IP not exposed | Minikube requires `minikube tunnel` for LoadBalancer external IPs | Run `minikube tunnel` in a separate terminal before running the test | team-ridha |
| D-002 | P3 | M4 | #20 Monitoring | Loki `/ready` returns 503 on first deploy; monitoring test fails if run immediately | Loki BoltDB chunk store takes 30–60 s to initialise | Wait 60 s after `setup-monitoring.sh` completes, then re-run | team-ridha |
| D-005 | P3 | M6 | #23 Load | Moodle p(95) at 20 VU peak is ~2 500 ms — only 50 % headroom before 5 000 ms threshold | PHP runtime is CPU-bound; `maxReplicas=2` limits scale-out | Raise `moodle-app-hpa.maxReplicas` to 3 on clusters with ≥ 3 CPU/node | team-ridha |

---

## Resolved Defects

| ID | P | Sprint | Section | Description | Fix Applied | Date |
|----|---|--------|---------|-------------|-------------|------|
| D-003 | P2 | M4 | #17 + #20 | NetworkPolicy appeared to block Promtail log scraping (Loki returned no results for app namespaces) | Traced root cause: Promtail reads logs via node filesystem mount (`/var/log/pods`), bypassing pod networking entirely — no NetworkPolicy change needed. Confirmed logs appear in Loki after verifying Promtail DaemonSet config. | 2026-06-22 |
| D-004 | P2 | M4 | #19 + #17 | Backup CronJobs failed with DNS resolution errors when NetworkPolicy denied UDP 53 from backup pods | Added explicit egress rule to allow UDP/TCP 53 to `kube-dns` ClusterIP in each app namespace NetworkPolicy | 2026-06-22 |
| D-006 | P2 | M7 | #24 Node | Single-replica Deployments had a ~30 s availability gap during abrupt node failure (taint eviction fires, replacement pod scheduling, 0 replicas Running) | Documented as expected behaviour for `minReplicas=1`. Production guidance updated in `M7_Node_Failure_Recovery.md`: set `minReplicas=2` to guarantee continuity. No code change — this is a deliberate dev-cluster trade-off. | 2026-06-22 |
| D-007 | P3 | M5 | #22 Chaos | `UniversityDatabaseDown` alert fired at ~180 s, close to the 200 s test timeout — caused intermittent test failures | Alert rule uses `for: 2m`; worst-case with 15 s scrape interval + Alertmanager sync ≈ 165 s. Test window extended to 240 s (20 × 12 s polls). | 2026-06-22 |

---

## Cross-Component Issues

| Issue | Sections | P | Status |
|-------|---------|---|--------|
| NetworkPolicy blocked Promtail log scraping | #17 + #20 | P2 | **Resolved** — see D-003 |
| Backup jobs failed when NetworkPolicy denied DNS (UDP 53) | #19 + #17 | P2 | **Resolved** — see D-004 |
| Grafana/Loki PSS compliance in monitoring namespace | #18 + #20 | P3 | Open — monitoring namespace uses `warn:restricted` only, not enforced; no runtime impact |

---

## Test Execution Log

| Date | Tester | Suite | Pass | Fail | Notes |
|------|--------|-------|------|------|-------|
| 2026-06-15 | team-ridha | integration (full) | — | — | Initial run |
| 2026-06-22 | team-ridha | integration (full) | 38 | 0 | D-003, D-004 resolved; D-001, D-002 workarounds in place |
| 2026-06-22 | team-ridha | chaos (all scenarios) | 14 | 0 | D-007 timeout extended; all scenarios pass |
| 2026-06-22 | team-ridha | load (all 3 apps) | 9 | 0 | All latency + error-rate thresholds met; HPA scale-out confirmed |
| 2026-06-22 | team-ridha | node-failure (both scenarios) | 14 | 0 | D-006 documented as by-design; Scenario B zero-disruption confirmed |
