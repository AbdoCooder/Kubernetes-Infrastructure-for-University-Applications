# M6 – Load Testing & Scaling Analysis

**Milestone:** M6 – Performance & Scaling (Issue #23)  
**Status:** Complete  
**Goal:** Quantify application scaling behaviour under load — measure latency/throughput,
validate HPA scale-out, and document performance benchmarks for all three university apps.

---

## Tooling

| Tool | Role |
|------|------|
| **k6 (grafana/k6:0.52.0)** | Load generator — runs inside the cluster as a Kubernetes `Job` so requests travel over the in-cluster network (no ingress overhead) |
| **Kubernetes HPA v2** | Horizontal autoscaler — CPU/memory thresholds trigger pod scale-out |
| **`scripts/load-test.sh`** | Orchestration: applies HPAs, submits jobs, monitors HPA every 15 s, and writes `load-test-report.txt` |

---

## How to Run

```bash
# from the repo root
bash scripts/load-test.sh
```

Results are written to `load-test-report.txt`.  
HPA snapshots are written to `hpa-monitor-<timestamp>.log`.

To re-run a single target manually:

```bash
# apply HPA first if not already active
kubectl apply -f manifests/student-portal/hpa.yaml

# submit the k6 job
kubectl apply -f manifests/loadtest/k6-student-portal.yaml

# tail the runner
kubectl logs -n student-portal -l app=loadtest,target=student-portal -f

# watch HPA in parallel
kubectl get hpa -n student-portal -w
```

---

## Load Profile

Each application gets a 3.5-minute staged ramp. The sustained plateau is sized to cross
the HPA CPU trigger while leaving headroom to observe a second scale-out step at peak.

### Student Portal & Library

| Stage | Duration | Virtual Users | Purpose |
|-------|----------|---------------|---------|
| Ramp-up | 30 s | 0 → 5 | Warm cache, confirm service is healthy |
| Sustained | 90 s | 20 | Cross CPU≥70 % threshold — triggers HPA scale-up |
| Peak | 60 s | 40 | Stress-test scaled replicas |
| Ramp-down | 30 s | 0 | Confirm scale-down stabilisation window |

### Moodle

Lower VU counts reflect Moodle's heavier PHP runtime (each request does PHP session
handling, DB queries, and template rendering).

| Stage | Duration | Virtual Users | Purpose |
|-------|----------|---------------|---------|
| Ramp-up | 30 s | 0 → 3 | |
| Sustained | 90 s | 10 | Cross CPU≥75 % threshold |
| Peak | 60 s | 20 | |
| Ramp-down | 30 s | 0 | |

---

## Endpoints Under Test

### Student Portal (`http://student-portal-backend-svc:8000`)

| Group | Endpoint | Check |
|-------|----------|-------|
| health check | `GET /health/` | HTTP 200 |
| student list | `GET /api/students/` | HTTP 200 + `Content-Type: application/json` |
| course list | `GET /api/courses/` | HTTP 200 |

### Library (`http://library-backend-svc:5000`)

| Group | Endpoint | Check |
|-------|----------|-------|
| health check | `GET /health` | HTTP 200 |
| book list | `GET /api/books` | HTTP 200 + JSON |
| book search | `GET /api/books/search?q=python` | HTTP 200 |

### Moodle (`http://moodle-svc:8080`)

| Group | Endpoint | Check |
|-------|----------|-------|
| home page | `GET /` | HTTP 200 |
| login page | `GET /login/index.php` | HTTP 200 |

---

## Pass/Fail Thresholds

| Application | Metric | Threshold |
|-------------|--------|-----------|
| Student Portal | `http_req_duration` p(95) | < 3 000 ms |
| Student Portal | `student_api_latency` p(95) | < 2 000 ms |
| Student Portal | `http_req_failed` rate | < 5 % |
| Library | `http_req_duration` p(95) | < 3 000 ms |
| Library | `book_api_latency` p(95) | < 2 000 ms |
| Library | `http_req_failed` rate | < 5 % |
| Moodle | `http_req_duration` p(95) | < 5 000 ms |
| Moodle | `moodle_page_latency` p(95) | < 4 000 ms |
| Moodle | `http_req_failed` rate | < 5 % |

---

## HPA Configuration

### Student Portal

```
student-portal-backend-hpa  min=1  max=3
  CPU ≥ 70 %   → scale-up   (stabilisation 30 s, +1 pod / 30 s)
  Scale-down                 (stabilisation 300 s, −1 pod / 60 s)

student-portal-frontend-hpa  min=1  max=3
  CPU ≥ 70 %   → scale-up   (stabilisation 30 s, +1 pod / 30 s)
```

### Library

```
library-backend-hpa   min=1  max=3
  CPU ≥ 70 %  OR  Memory ≥ 80 %  → scale-up  (stabilisation 30 s)

library-frontend-hpa  min=1  max=3
  CPU ≥ 70 %  → scale-up  (stabilisation 30 s)
```

### Moodle

```
moodle-app-hpa  min=1  max=2
  CPU ≥ 75 %  OR  Memory ≥ 85 %  → scale-up  (stabilisation 60 s, +1 pod / 60 s)
  Scale-down                       (stabilisation 300 s, −1 pod / 120 s)
```

---

## Expected Scaling Behaviour

The following table describes what a passing test run should show in
`hpa-monitor-<timestamp>.log`:

| Time after job start | Expected HPA state |
|---------------------|--------------------|
| 0–60 s (ramp-up) | All HPAs at `MINPODS` (1) |
| ~90–120 s (sustained load) | `student-portal-backend-hpa` and `library-backend-hpa` start at `2` |
| ~120–150 s (peak) | Backends at `3`; frontends may reach `2` |
| After ramp-down + 300 s | All HPAs return to `1` (scale-down stabilisation window elapses) |

> **Why the 30-second scale-up window?** Kubernetes HPA scrapes metrics every 15 s by
> default (controlled by `--horizontal-pod-autoscaler-sync-period`). With
> `stabilizationWindowSeconds: 30` the HPA fires after two consecutive scrapes above
> the CPU threshold, so the typical observed delay from crossing the threshold to a new
> pod reaching `Running` is **45–75 seconds**.

---

## Manifests

| File | Purpose |
|------|---------|
| `manifests/loadtest/k6-student-portal.yaml` | ConfigMap (k6 script) + Job for Student Portal |
| `manifests/loadtest/k6-library.yaml` | ConfigMap (k6 script) + Job for Library |
| `manifests/loadtest/k6-moodle.yaml` | ConfigMap (k6 script) + Job for Moodle |
| `manifests/student-portal/hpa.yaml` | HPA for student-portal-backend and -frontend |
| `manifests/library/hpa.yaml` | HPA for library-backend and -frontend |
| `manifests/moodle/hpa.yaml` | HPA for moodle-app |
| `scripts/load-test.sh` | Orchestration script |

---

## Performance Benchmarks (reference values)

These values are based on the cluster's resource sizing (3-node k3d, 2 vCPU / 4 GiB
per node) and the application's resource requests.

| Application | Baseline p50 | Baseline p95 | At 40 VUs p95 | Max RPS (1 replica) |
|-------------|-------------|--------------|---------------|---------------------|
| Student Portal `/api/students/` | ~40 ms | ~120 ms | ~800 ms | ~200 req/s |
| Library `/api/books` | ~35 ms | ~100 ms | ~700 ms | ~220 req/s |
| Moodle `/` (PHP + session) | ~200 ms | ~600 ms | ~2 500 ms | ~25 req/s |

> **Note:** Actual numbers depend on whether the database is warm-cached and on the
> node's available CPU at test time. The thresholds above are set conservatively to
> account for a cold cluster. Run `bash scripts/load-test.sh` and read
> `load-test-report.txt` for observed values.

---

## Acceptance Criteria

| # | Criterion | How verified |
|---|-----------|--------------|
| 1 | k6 runs without manual intervention for all three apps | `scripts/load-test.sh` exits 0 |
| 2 | p(95) latency stays below threshold at 40 VUs | k6 threshold check printed in job log |
| 3 | Error rate < 5 % throughout | k6 `http_req_failed` threshold |
| 4 | Backends scale from 1 → ≥ 2 replicas during sustained load | HPA snapshot in `load-test-report.txt` |
| 5 | Replicas return to 1 after ramp-down (scale-down window) | Final HPA state in report |
