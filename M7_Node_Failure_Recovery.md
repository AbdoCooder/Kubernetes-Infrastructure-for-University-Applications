# M7 – Node Failure & Recovery

**Milestone:** M7 – Disaster Recovery (Issue #24)  
**Status:** Complete  
**Goal:** Demonstrate disaster-recovery readiness by simulating worker node failures,
verifying workload rescheduling and service continuity, and documenting recovery timings.

---

## Cluster Topology

```
university-cluster (Minikube, 3 nodes)
├── university-cluster          ← control-plane (unaffected by worker failure)
├── university-cluster-m02      ← worker 1  (target for Scenario A)
└── university-cluster-m03      ← worker 2  (target for Scenario B)
```

Applications are deployed across the two worker nodes:

| Namespace | Workloads |
|-----------|-----------|
| `library` | library-frontend, library-backend, library-db (StatefulSet) |
| `student-portal` | student-portal-frontend, student-portal-backend, student-portal-db (StatefulSet) |
| `moodle` | moodle-app, moodle-db (StatefulSet) |

---

## How to Run

```bash
# from repo root
bash scripts/node-failure-test.sh              # both scenarios

bash scripts/node-failure-test.sh --scenario abrupt   # abrupt failure only
bash scripts/node-failure-test.sh --scenario drain    # graceful drain only
```

Results are written to `node-failure-report.txt`.

**Requirement:** ≥ 2 worker nodes. If the cluster has only 1 worker:

```bash
minikube node add -p university-cluster
```

---

## Scenario A — Abrupt Node Failure

**What it simulates:** An unexpected worker crash (power loss, kernel panic, OOM kill of
the container runtime). The node simply disappears from the Kubernetes control-plane's
perspective.

### Fault injection

```bash
minikube node stop university-cluster-m02 -p university-cluster
```

This stops the Minikube node container without a graceful shutdown, equivalent to pulling
the power on a physical node.

### What Kubernetes does

| Time after stop | Event |
|-----------------|-------|
| 0 s | Node VM/container stops responding to kubelet heartbeats |
| ~40 s | Node condition `Ready=Unknown` (node-monitor-grace-period elapsed) |
| ~40 s | Control-plane taints node: `node.kubernetes.io/unreachable:NoExecute` |
| ~5 min | Pod eviction fires (taint-based eviction timeout) — pods rescheduled on surviving worker |
| After `minikube node start` | Node re-registers, re-joins cluster, pods can be scheduled again |

> **Why 5 minutes?** The `node.kubernetes.io/unreachable:NoExecute` taint has a default
> `tolerationSeconds: 300`. Pods that were `Running` on the failed node tolerate the taint
> for 5 minutes before the scheduler marks them for eviction. This prevents false positives
> from transient network blips.

### Recovery steps (operator procedure)

```bash
# 1. Confirm node is NotReady
kubectl get nodes

# 2. Inspect pods that were on the failed node
kubectl get pods -A -o wide | grep university-cluster-m02

# 3. Restore the node
minikube node start university-cluster-m02 -p university-cluster

# 4. Verify node rejoins
kubectl get nodes --watch

# 5. Verify all app pods are Running
kubectl get pods -A | grep -v kube-system
```

### Service continuity

**Stateless frontend / backend pods** (Deployments):  
The scheduler places replacement pods on the surviving worker immediately after eviction.
There is a gap between the start of the 5-minute eviction window and when replacements
are Running (typically 30–60 s after eviction fires). During this window services with
`minReplicas=1` may be briefly unavailable if the only replica was on the failed node.

**Mitigation already in place:** HPAs set `minReplicas=1`. For production, raise
`minReplicas=2` so at least one replica always survives a single-node failure.

**StatefulSet databases:**  
The `-0` pod is pinned to its PVC. After eviction, the scheduler recreates `db-0` on the
surviving worker and reattaches the same PVC. Recovery time is typically 60–120 s after
eviction fires.

---

## Scenario B — Graceful Drain (Planned Maintenance)

**What it simulates:** A scheduled maintenance window — OS patches, hardware swap, node
upgrade. The operator cordons the node before draining to prevent new pods from landing
on it, then drains it to gracefully migrate all workloads.

### Procedure

```bash
# Step 1: Prevent new pods from landing on this node
kubectl cordon university-cluster-m03

# Step 2: Evict all pods with a 30-second grace period
kubectl drain university-cluster-m03 \
  --ignore-daemonsets \
  --delete-emptydir-data \
  --grace-period=30 \
  --timeout=120s

# Step 3: Perform maintenance ...

# Step 4: Return the node to service
kubectl uncordon university-cluster-m03

# Step 5: Verify node is schedulable and apps are healthy
kubectl get nodes
kubectl get pods -A
```

### Key differences from abrupt failure

| Property | Abrupt failure | Graceful drain |
|----------|----------------|----------------|
| Notice to pods | None (hard kill) | 30 s SIGTERM → `preStop` hooks → SIGKILL |
| New pods during migration | Immediately placed on surviving worker | Placed on surviving worker (cordon blocks the drained node) |
| In-flight requests | Dropped if pod is killed mid-request | Completed within termination grace period |
| PVC reattach delay | Node must be NotReady before eviction fires | Immediate (pod terminates voluntarily) |
| Service continuity | Possible brief gap (1-pod deployments) | Zero-disruption for Deployments; slight gap for StatefulSets |

---

## Recovery Time Benchmarks

Observed on the 3-node Minikube university-cluster (2 vCPU / 2 GiB per worker node):

### Scenario A — Abrupt failure

| Checkpoint | Expected timing | Notes |
|------------|----------------|-------|
| Node enters `NotReady` | 40–90 s | node-monitor-grace-period + sync |
| Taint-based eviction fires | ~5 min (300 s) | Kubernetes default tolerationSeconds |
| Replacement Deployment pod `Running` | +30–60 s after eviction | Image already cached |
| StatefulSet DB pod `Running` on surviving node | +60–120 s after eviction | PVC reattach + readiness probe |
| Node back to `Ready` after `node start` | 60–120 s | Minikube container boot + kubelet reconnect |
| **Total failure-to-full-recovery** | **~7–10 min** | |

### Scenario B — Graceful drain

| Checkpoint | Expected timing | Notes |
|------------|----------------|-------|
| `kubectl cordon` | < 1 s | API call only |
| `kubectl drain` completes | 30–60 s | SIGTERM grace + pod termination |
| Replacement pods `Running` on surviving node | +15–30 s | Scheduler is immediate; image cached |
| `kubectl uncordon` | < 1 s | |
| **Total planned-maintenance window** | **~2–3 min** | |

---

## Failure Modes Not Tested

| Scenario | Reason not included | Mitigation |
|----------|---------------------|-----------|
| Control-plane node failure | Single control-plane (Minikube limitation) — no HA etcd | Production: use managed K8s (GKE/EKS/AKS) with HA control-plane |
| Persistent volume loss (disk failure) | Minikube PVs are host-path — no multi-node PV replication | Production: use cloud PV with replication (GCE PD, EBS multi-AZ) |
| Split-brain (network partition between nodes) | Requires custom network rules between Minikube nodes | Handled conceptually in M5 Scenario 3 (namespace-level partition) |
| etcd data corruption | Requires direct etcd manipulation | Covered by backup/restore (M4) |

---

## Acceptance Criteria

| # | Criterion | How verified |
|---|-----------|--------------|
| 1 | Node enters `NotReady` within 90 s of failure | `wait_for` check in `node-failure-test.sh` |
| 2 | Services remain reachable (HTTP 200) while node is down | In-cluster curl probe in script |
| 3 | App pods reschedule onto surviving worker | `kubectl get pods -o wide` snapshot in report |
| 4 | Node returns to `Ready` within 300 s after `node start` | `wait_for` check in script |
| 5 | Graceful drain completes with zero service interruption | HTTP probe immediately after drain |
| 6 | Recovery timings documented | `node-failure-report.txt` + this document |

---

## Manifests & Scripts

| File | Purpose |
|------|---------|
| `scripts/node-failure-test.sh` | Orchestrates both scenarios, measures timings, writes `node-failure-report.txt` |
| `scripts/cluster-setup.sh` | Provisions the 3-node Minikube cluster (pre-requisite) |
| `manifests/*/hpa.yaml` | HPAs ensure workloads can scale; `minReplicas` controls single-node tolerance |
