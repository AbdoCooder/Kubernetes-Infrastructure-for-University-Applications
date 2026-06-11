# Deployment Readiness – Team Verification

**Deadline:** 2026-05-28 (evening)
**Cluster:** `university-cluster`
**Namespace:** `team-test`

---

## How to Complete Your Entry

1. Make sure the cluster is running:
   ```bash
   minikube status -p university-cluster
   # if stopped:
   minikube start -p university-cluster
   ```

2. Run your personal deployment test (replace with your name):
   ```bash
   chmod +x scripts/test-deployment.sh
   ./scripts/test-deployment.sh <your-name>
   ```

3. If all checks pass, fill in your row in the **Member Status** table below.

4. Once all members are done, run the team-wide verifier:
   ```bash
   chmod +x scripts/verify-all-deployments.sh
   ./scripts/verify-all-deployments.sh
   ```

5. Paste the summary output in the **Verification Output** section below.

6. Sign off in the **Team Sign-Off** section.

---

## Member Status

> Fill in your row after running `test-deployment.sh`.

| Member | Date | Pod Status | Node Scheduled | Log Errors | HTTP Check | Result |
|--------|------|------------|----------------|------------|------------|--------|
| abdo | — | — | — | — | — | ⬜ Pending |
| ridha | — | — | — | — | — | ⬜ Pending |
| member3 | — | — | — | — | — | ⬜ Pending |

**Result key:** ✅ Pass · ❌ Fail · ⬜ Pending

---

## Verification Output

> Paste the output of `./scripts/verify-all-deployments.sh` here once all members have deployed.

```
(paste output here)
```

---

## Blockers

> Record any issue that prevented a member from deploying.
> Use one row per blocker. Keep this table updated — do not delete resolved rows.

| # | Member | Blocker Description | Severity | Status |
|---|--------|---------------------|----------|--------|
| 1 | — | — | — | — |

**Severity:** `high` (blocks deployment) · `medium` (workaround exists) · `low` (cosmetic)
**Status:** `open` · `in progress` · `resolved`

---

## Resolutions

> For each resolved blocker, document the fix here so the team can reuse the solution.

### Resolution Template

```
**Blocker #:** <number>
**Member:** <name>
**Root cause:** <what caused it>
**Fix:** <exact commands or steps that resolved it>
**Verified by:** <who confirmed the fix worked>
```

---

## Common Issues and Fixes

These are known issues the team may encounter:

### 1. `kubectl: command not found`

The cluster setup script installs kubectl automatically. If it is missing:

```bash
./scripts/cluster-setup.sh
```

### 2. Cluster not running

```bash
minikube start -p university-cluster
# wait ~60s then retry
./scripts/test-deployment.sh <your-name>
```

### 3. Kubeconfig not pointing to university-cluster

```bash
# Check current context
kubectl config current-context

# Switch to university-cluster
kubectl config use-context university-cluster

# Or use your personal kubeconfig
export KUBECONFIG=/path/to/member-<your-name>.kubeconfig
```

### 4. Pod stuck in `Pending`

Usually a node resource issue on Minikube:

```bash
# Check node resource pressure
kubectl describe nodes | grep -A5 "Conditions:"

# Check pod events
kubectl describe pod <pod-name> -n team-test
```

If the node is under memory pressure, stop other processes and retry.

### 5. Pod stuck in `ImagePullBackOff`

```bash
# Check pod events
kubectl describe pod <pod-name> -n team-test | tail -20
```

If you are on a restricted network, pull the image manually:

```bash
minikube ssh -p university-cluster -- docker pull nginx:alpine
```

### 6. Permission denied when running scripts

```bash
chmod +x scripts/test-deployment.sh
chmod +x scripts/verify-all-deployments.sh
```

### 7. `sed: invalid option` on macOS

The scripts use GNU sed syntax. On macOS install it:

```bash
brew install gnu-sed
export PATH="/usr/local/opt/gnu-sed/libexec/gnubin:$PATH"
```

---

## Cleanup

After all members have verified their deployment, clean up the test namespace:

```bash
kubectl delete namespace team-test
```

This removes all test pods, services, and configmaps created during this task.

---

## Team Sign-Off

> Each member adds their sign-off line once their test passes.
> Format: `- **Name** — confirmed YYYY-MM-DD HH:MM`

- **abdo** — _(pending)_
- **ridha** — _(pending)_
- **member3** — _(pending)_

---

**Task is DONE when all three members have signed off above.**
