# Build & Deploy Workflow

This document is the single reference for the complete path from source code
to a running application in the cluster. It also serves as the evidence
checklist: every `[CAPTURE]` item must be completed before the report chapter
is submitted for review.

---

## Workflow Overview

```
Source code
    │
    ▼
docker build  (multi-stage Dockerfile)
    │
    ├─── local target ──► minikube docker daemon  ──► imagePullPolicy: IfNotPresent
    │
    └─── registry target ► Docker Hub / GHCR      ──► imagePullSecrets: regcred
                                    │
                                    ▼
                            kubectl apply  (in order)
                                    │
                          namespace → secret/configmap
                                    │
                                   PVC
                                    │
                             DB deployment
                                    │
                          backend deployment
                                    │
                          frontend deployment
                                    │
                                    ▼
                        ./scripts/validate-networking.sh
                        ./scripts/validate-endpoints.sh
```

---

## Step 1 — Build Images

### Local (Minikube) build

Use this when working locally. Images are loaded directly into the Minikube
Docker daemon — no push to a registry, no pull credentials required.

```bash
./scripts/build-push-images.sh local 1.0.0
```

**What happens:**
- The script runs `eval $(minikube docker-env -p university-cluster)` to
  point the Docker CLI at Minikube's daemon.
- All five images are built with the version tag `1.0.0` and `latest`.
- Images are immediately available to the cluster without a pull.

**Expected output:**
```
[INFO]  Building student-portal-frontend:1.0.0
[INFO]    ✔ Build succeeded: universityproject/student-portal-frontend:1.0.0
[INFO]  Building student-portal-backend:1.0.0
[INFO]    ✔ Build succeeded: universityproject/student-portal-backend:1.0.0
...
  Built: 5  |  Failed: 0
```

`[CAPTURE evidence-01] Terminal output of build-push-images.sh local 1.0.0 — all 5 images built successfully`

### Verify images in Minikube

```bash
eval $(minikube docker-env -p university-cluster)
docker images | grep universityproject
```

`[CAPTURE evidence-02] docker images output showing all 5 images with correct tags and sizes`

### Registry build and push

Use this when the team shares images via Docker Hub.

```bash
docker login
export REGISTRY_USER=<your-dockerhub-username>
export REGISTRY_PASSWORD=<access-token>
REGISTRY=docker.io/${REGISTRY_USER} ./scripts/build-push-images.sh registry 1.0.0
```

After pushing, configure pull secrets in the cluster:
```bash
REGISTRY_USER=<user> REGISTRY_PASSWORD=<token> ./scripts/setup-registry-secret.sh
```

`[CAPTURE evidence-03 — registry only] docker push output for all 5 images`

---

## Step 2 — Deploy to Cluster

### Full deployment (all apps)

```bash
./scripts/deploy-manifests.sh
```

This applies manifests in the correct dependency order for all three applications.

### Single-app deployment

```bash
./scripts/deploy-manifests.sh student-portal
./scripts/deploy-manifests.sh moodle
./scripts/deploy-manifests.sh library
```

### Manual apply (reference order)

If running `kubectl apply` manually, always follow this order within each app:

```bash
NS=student-portal   # change for each app

kubectl apply -f manifests/${NS}/namespace.yaml
kubectl apply -f manifests/${NS}/configmap.yaml
kubectl apply -f manifests/${NS}/secret.yaml
kubectl apply -f manifests/${NS}/pvc.yaml
kubectl apply -f manifests/${NS}/postgres.yaml     # or mariadb.yaml for moodle
kubectl apply -f manifests/${NS}/backend.yaml      # or app.yaml for moodle
kubectl apply -f manifests/${NS}/frontend.yaml
kubectl apply -f manifests/${NS}/network-policy.yaml
kubectl apply -f manifests/${NS}/resource-quota.yaml
```

`[CAPTURE evidence-04] kubectl apply output for one complete application (student-portal recommended)`

---

## Step 3 — Verify Pod Readiness

```bash
# Watch pods come up in real time
kubectl get pods -n student-portal -w
kubectl get pods -n moodle -w
kubectl get pods -n library -w

# One-shot status across all namespaces
kubectl get pods -A | grep -E "student-portal|moodle|library"
```

`[CAPTURE evidence-05] kubectl get pods -A output with all application pods in Running state`

Check rollout status for each deployment:

```bash
kubectl rollout status deployment/student-portal-frontend -n student-portal
kubectl rollout status deployment/student-portal-backend  -n student-portal
kubectl rollout status deployment/student-portal-db       -n student-portal
# repeat for moodle and library
```

`[CAPTURE evidence-06] kubectl rollout status output showing "successfully rolled out" for each deployment`

---

## Step 4 — Validate Networking

```bash
./scripts/validate-networking.sh
```

`[CAPTURE evidence-07] validate-networking.sh output — all checks passing`

---

## Step 5 — Validate Endpoints

```bash
./scripts/validate-endpoints.sh
```

`[CAPTURE evidence-08] validate-endpoints.sh output — all checks passing`

---

## Step 6 — Access Applications in Browser

Start the tunnel in a separate terminal:

```bash
minikube tunnel -p university-cluster
```

Then open:
- http://student.university.local
- http://moodle.university.local
- http://library.university.local

`[CAPTURE evidence-09] Browser screenshot — Student Portal homepage loading`
`[CAPTURE evidence-10] Browser screenshot — Moodle login page loading`
`[CAPTURE evidence-11] Browser screenshot — Library homepage loading`

---

## Step 7 — Check Persistent Storage

```bash
kubectl get pvc -n student-portal
kubectl get pvc -n moodle
kubectl get pvc -n library
```

All PVCs should show `STATUS: Bound`.

`[CAPTURE evidence-12] kubectl get pvc -A output showing all PVCs Bound`

---

## Step 8 — Inspect Resource Usage

```bash
kubectl top pods -n student-portal
kubectl top pods -n moodle
kubectl top pods -n library
kubectl top nodes
```

`[CAPTURE evidence-13] kubectl top pods output for all namespaces`

Check quota usage:

```bash
kubectl describe resourcequota -n student-portal
kubectl describe resourcequota -n moodle
kubectl describe resourcequota -n library
```

`[CAPTURE evidence-14] kubectl describe resourcequota showing Used vs Hard values`

---

## Evidence Checklist

Use this table to track which captures have been taken. A report section
cannot be submitted for review until all its required items are checked.

| ID | Description | Required for | Done |
|----|-------------|-------------|------|
| evidence-01 | build-push-images.sh success output | §5.1 | ☐ |
| evidence-02 | docker images — all 5 images listed | §5.1 | ☐ |
| evidence-03 | docker push output (registry scenario) | §5.1 | ☐ |
| evidence-04 | kubectl apply output — student-portal | §5.2 | ☐ |
| evidence-05 | kubectl get pods -A — all pods Running | §5.2 | ☐ |
| evidence-06 | kubectl rollout status — all deployments | §5.2 | ☐ |
| evidence-07 | validate-networking.sh — all ✔ | §5.6 | ☐ |
| evidence-08 | validate-endpoints.sh — all ✔ | §5.6 | ☐ |
| evidence-09 | Browser: Student Portal loading | §5.3 / demo | ☐ |
| evidence-10 | Browser: Moodle login page | §5.3 / demo | ☐ |
| evidence-11 | Browser: Library homepage | §5.3 / demo | ☐ |
| evidence-12 | kubectl get pvc -A — all Bound | §5.4 | ☐ |
| evidence-13 | kubectl top pods — all namespaces | §7.2 | ☐ |
| evidence-14 | kubectl describe resourcequota — all namespaces | §7.2 | ☐ |

### Screenshot naming convention

Save all screenshots as:
```
docs/diagrams/evidence-<id>-<short-description>.png
```

Examples:
```
docs/diagrams/evidence-01-build-success.png
docs/diagrams/evidence-05-all-pods-running.png
docs/diagrams/evidence-09-student-portal-browser.png
```

Then replace the corresponding `[INSERT Figure X.Y – ...]` tag in
`docs/report/chapter5-containerization.md` with:

```markdown
![Figure 5.X – description](../diagrams/evidence-XX-description.png)
*Figure 5.X – description*
```

---

## Troubleshooting Quick Reference

| Problem | Command | Likely cause |
|---------|---------|--------------|
| Pod stuck `Pending` | `kubectl describe pod <name> -n <ns>` | PVC not bound, no node capacity |
| Pod `ImagePullBackOff` | `kubectl describe pod <name> -n <ns>` | Wrong image name, missing regcred |
| Pod `CrashLoopBackOff` | `kubectl logs <name> -n <ns>` | App crash, bad env var, DB not ready |
| Service unreachable | `kubectl get svc -n <ns>` | Label selector mismatch |
| PVC stuck `Pending` | `kubectl describe pvc <name> -n <ns>` | No default StorageClass |
| DNS failure | `kubectl exec <pod> -- nslookup <svc>` | CoreDNS not running |
