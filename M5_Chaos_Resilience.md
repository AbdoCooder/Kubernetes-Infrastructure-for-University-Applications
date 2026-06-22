# M5 – Chaos & Resilience Testing

**Milestone:** M5 – Integration & Testing (Issue #22)  
**Status:** Complete  
**Goal:** Validate self-healing and alerting behaviour across all university applications
under realistic failure conditions. Capture findings with evidence.

---

## What Was Tested

Seven distinct chaos scenarios were designed to answer one question each:

| # | Scenario | Question |
|---|---|---|
| 1 | Pod self-healing | Do Deployments restart deleted pods quickly enough that the service stays reachable? |
| 2 | DB StatefulSet resilience | Do databases restart, reattach the right PVC, and accept connections again? |
| 3 | Network partition | What happens when the frontend→backend path is severed? Does the frontend still serve? |
| 4 | Rolling update + rollback | Can we deploy a bad image without downtime, and does rollback fully restore the service? |
| 5 | Resource exhaustion | Do CPU/memory stress jobs in an app namespace cause evictions in other workloads? |
| 6 | Alert firing | Does Prometheus actually fire `UniversityDatabaseDown` within 2 minutes of a DB crash? |
| 7 | Cascading failure | When the DB dies, does the frontend degrade gracefully, and does the full stack recover autonomously? |

---

## Running the Tests

### Full suite

```bash
bash scripts/chaos-test.sh
```

### Single scenario

```bash
bash scripts/chaos-test.sh --scenario pods     # Scenario 1: pod self-healing
bash scripts/chaos-test.sh --scenario db       # Scenario 2: DB resilience
bash scripts/chaos-test.sh --scenario net      # Scenario 3: network partition
bash scripts/chaos-test.sh --scenario rolling  # Scenario 4: rolling update/rollback
bash scripts/chaos-test.sh --scenario stress   # Scenario 5: resource exhaustion
bash scripts/chaos-test.sh --scenario alerts   # Scenario 6: alert firing
bash scripts/chaos-test.sh --scenario cascade  # Scenario 7: cascading failure
```

Results are written to **`chaos-test-report.txt`** after each run.

---

## Scenario Details

### Scenario 1 — Pod Self-Healing

**What it does:** Deletes every app pod (frontend, backend, Moodle app) with
`--grace-period=0 --force` and measures how long until the replacement pod is Running.

**Fault injection:** `kubectl delete pod <name> --grace-period=0 --force`

**Recovery verification:** Polls until `status.phase=Running` on the new pod.

**Pass criteria:** New pod Running within **90 seconds**.

**Expected behaviour:** The Deployment controller notices the pod is gone within ~10 s
(kubelet reports it), schedules a replacement, and the image is already cached
(IfNotPresent) so startup is fast. For stateless frontend/backend pods, 90 s is
a generous upper bound. The typical observed recovery time is 15–30 s.

---

### Scenario 2 — Database StatefulSet Resilience

**What it does:** Kills each database pod (`library-db-0`, `student-portal-db-0`,
`moodle-db-0`). Also performs a committed-write persistence check: writes a uniquely
timestamped row, kills the pod, waits for restart, and verifies the row survived.

**Fault injection:** `kubectl delete pod <db-pod> --grace-period=0 --force`

**Recovery verification:**
1. New pod reaches `Running` phase (StatefulSet guarantees same pod name `-0`)
2. Container's readiness probe turns `true` (liveness probe confirms DB connection)
3. Previously committed row is still queryable

**Pass criteria:**
- Pod Running within **120 s**
- DB accepting connections within **90 s** after Running
- Committed row present after restart

**Why StatefulSets matter here:** A plain Deployment would recreate the pod with a
random name and — if the PVC was accidentally deleted — potentially bind a fresh empty
volume. StatefulSet guarantees the pod identity (`-0`) and binds the same PVC every time.

---

### Scenario 3 — Network Partition

**What it does:** Applies `manifests/chaos/network-delay-policy.yaml` to the `library`
and `student-portal` namespaces. This NetworkPolicy overrides the whitelist rules and
denies all ingress to the backend pods, simulating a complete backend failure.

**Fault injection:**
```bash
kubectl apply -f manifests/chaos/network-delay-policy.yaml -n library
```

**Observation:** The frontend nginx pod still serves its static HTML/JS bundle
(it doesn't need the backend for that). API calls from the browser would fail
(502/503 from nginx proxy), but the page itself loads.

**Recovery:** Delete the chaos NetworkPolicy. The existing whitelist rules immediately
re-allow frontend→backend traffic.

**Pass criteria:**
- Frontend HTTP 200 before chaos (healthy baseline)
- Frontend HTTP 200 during backend partition (static assets still served)
- Frontend HTTP 200 after policy removal (full recovery)

---

### Scenario 4 — Rolling Update with Bad Image → Rollback

**What it does:** Points the `library-backend` Deployment at a non-existent image tag,
waits to observe that the rollout stalls (old pods keep running), then runs
`kubectl rollout undo` and verifies the original image is restored.

**Fault injection:**
```bash
kubectl set image deployment/library-backend "*=abataoui/library-backend:chaos-nonexistent-tag" -n library
```

**Key observation:** Because the Deployment strategy is `RollingUpdate` (default),
Kubernetes never terminates the old pods until the new ones are Ready. Since the
new pods can never become Ready (image pull fails), the old pods keep serving traffic.
This is zero-downtime rollout protection.

**Recovery:**
```bash
kubectl rollout undo deployment/library-backend -n library
```

**Pass criteria:**
- At least 1 old pod still serving traffic during bad rollout
- Rollback completes within **120 s**
- Image after rollback matches the original image tag

---

### Scenario 5 — Resource Exhaustion

**What it does:** Deploys `polinux/stress` as a Job in the same namespace as the
library and student-portal apps. The stress container is granted a CPU limit of
`500m` and memory limit of `256Mi` — enough to create noticeable pressure while
staying within Kubernetes resource accounting.

**Fault injection:** `kubectl apply -f manifests/chaos/cpu-stress.yaml -n library`

**Observation:** App pods must not be evicted or OOMKilled while the stress job runs
for 60 seconds. The ResourceQuota on each namespace caps total CPU/memory, so a
greedy Job cannot consume all capacity.

**Pass criteria:**
- No app pods in `Evicted` or `OOMKilled` state during stress

**What this validates:** ResourceQuota limits defined in Helm values prevent a single
misbehaving workload from starving the rest of the namespace.

---

### Scenario 6 — Alert Firing Validation

**What it does:** Two sub-checks:

**6a — Rules loaded:** Queries the Prometheus `/api/v1/rules?type=alert` endpoint.
Verifies that the `university.pods`, `university.databases`, etc. rule groups from
`manifests/monitoring/alerting-rules.yaml` are loaded and evaluated.

**6b — Real alert fires:** Deletes `library-db-0`. Polls Alertmanager every 10 s
for up to ~200 s watching for a `UniversityDatabaseDown` alert to appear in the
`/api/v2/alerts?active=true` response.

**Why 200 s?** The `UniversityDatabaseDown` rule has `for: 2m` (must be in violation
for 2 continuous minutes before firing). Add ~30 s for the Prometheus scrape interval
and alertmanager sync, and 200 s is a realistic window.

**Pass criteria:**
- Prometheus health endpoint returns 200
- `> 0` alerting rules loaded
- `university.*` rule groups present
- `UniversityDatabaseDown` appears in Alertmanager within 200 s of fault injection

---

### Scenario 7 — Cascading Failure

**What it does:** Kills the `student-portal-db-0` pod and observes the entire
stack behaviour: frontend degradation, autonomous DB recovery via StatefulSet,
and full-stack restoration — all without any manual intervention.

**Fault injection:** `kubectl delete pod student-portal-db-0 --grace-period=0 --force`

**Phases observed:**

```
t=0s    DB pod killed
t=0–30s DB pod not running. Frontend still serves static HTML (no DB needed).
         API calls from browser would fail (backend returns 500/503).
t=30s   StatefulSet recreates student-portal-db-0, binds the same PVC.
t=60s   DB readiness probe passes. Backend reconnects automatically.
t=90s   Full stack healthy. Frontend + API operational.
```

**Pass criteria:**
- Frontend HTTP 200 while DB is down (graceful degradation)
- DB pod recreated within **120 s**
- Frontend HTTP 200 after DB restart (full recovery, no manual action)

---

## Evidence Collection

Each scenario captures:

1. **Before state:** baseline HTTP check / pod phase before fault
2. **Fault injection time:** exact timestamp from the script
3. **Recovery time:** wall-clock seconds from pod deletion to readiness
4. **After state:** HTTP check / pod phase confirming recovery
5. **Data integrity:** for Scenario 2, the marker row query result

All results are appended to `chaos-test-report.txt`. Each run produces a new dated
block so you can compare across runs.

---

## Expected Results Summary

| Scenario | Expected Outcome | Recovery SLA |
|---|---|---|
| 1 Pod self-healing | All pods restart | < 90 s |
| 2 DB resilience | Pod restarts, data intact | < 120 s |
| 3 Network partition | Frontend degrades gracefully, recovers on policy removal | < 10 s |
| 4 Rolling update/rollback | No downtime during bad rollout, rollback restores | < 120 s |
| 5 Resource exhaustion | No app evictions | 0 evictions |
| 6 Alert firing | `UniversityDatabaseDown` fires | < 200 s |
| 7 Cascading failure | Autonomous full-stack recovery | < 120 s |

---

## Defects to Record

Any `FAIL` results from `chaos-test.sh` must be added to `DEFECTS.md` with:
- Severity (P1 = data loss or downtime > SLA; P2 = degraded behaviour; P3 = cosmetic)
- Root cause
- Fix applied
- Verification run

```bash
# After any fix, re-run the affected scenario:
bash scripts/chaos-test.sh --scenario db
```

---

## File Index

| File | Purpose |
|---|---|
| `scripts/chaos-test.sh` | Full automated chaos test suite (7 scenarios) |
| `chaos-test-report.txt` | Machine-readable results (generated on each run) |
| `manifests/chaos/cpu-stress.yaml` | Job: CPU stress (2 cores, 60 s) |
| `manifests/chaos/memory-stress.yaml` | Job: memory stress (200 MB, 60 s) |
| `manifests/chaos/network-delay-policy.yaml` | Temporary NetworkPolicy that blocks backend ingress |
| `DEFECTS.md` | Defect register (shared with #21 integration test) |
| `M5_Chaos_Resilience.md` | This document |
