# Networking & Registry Guide

## Overview

This document covers three topics that stabilize deployment reliability:

1. **Inter-pod networking** — how traffic flows inside the cluster and how NetworkPolicy locks it down
2. **Image pull configuration** — when imagePullSecrets are needed and how to set them up
3. **Resource requests/limits tuning** — how to read usage data and adjust values

---

## 1. Inter-Pod Networking

### Traffic flow per application

```
External browser
      │
      ▼
Nginx Ingress Controller  (ingress-nginx namespace)
      │
      │  port 80 / 8080
      ▼
  Frontend / App pod  ──────►  Backend pod  ──────►  Database pod
   (ClusterIP svc)          (ClusterIP svc)         (ClusterIP svc)
                              port 8000/5000          port 5432/3306
```

All inter-service communication uses **Kubernetes DNS** in the form:
```
<service-name>.<namespace>.svc.cluster.local
```

For example, the student-portal backend reaches its database at:
```
student-portal-db-svc.student-portal.svc.cluster.local:5432
```

Because they are in the same namespace, the short form also works:
```
student-portal-db-svc:5432
```

This is exactly what the `DB_HOST` ConfigMap value is set to.

---

### NetworkPolicy

`manifests/<app>/network-policy.yaml` is applied for each namespace.

| Policy name | Namespace | Effect |
|-------------|-----------|--------|
| `default-deny-ingress` | all 3 | Blocks all inbound traffic unless explicitly allowed |
| `allow-ingress-to-frontend` | student-portal, library | Only ingress-nginx can reach the frontend on port 80 |
| `allow-ingress-to-app` | moodle | Only ingress-nginx can reach moodle on port 8080 |
| `allow-frontend-to-backend` | student-portal, library | Only the frontend pod can reach the backend |
| `allow-backend-to-db` / `allow-app-to-db` | all 3 | Only the backend/app pod can reach the database |

**Databases are unreachable from any other namespace** — this is enforced by the
`default-deny-ingress` policy combined with the absence of any cross-namespace allow rule.

Apply NetworkPolicies:
```bash
kubectl apply -f manifests/student-portal/network-policy.yaml
kubectl apply -f manifests/moodle/network-policy.yaml
kubectl apply -f manifests/library/network-policy.yaml
```

Validate them:
```bash
./scripts/validate-networking.sh
```

---

### Cross-namespace isolation verification

The validation script checks that a pod in one namespace **cannot** reach a
database in another namespace. If a cross-namespace connection succeeds, the
NetworkPolicy CNI plugin may not be enforcing policies — this can happen on
Minikube with the `kindnet` CNI. Switch to `calico` if strict isolation is required:

```bash
# Rebuild the cluster with Calico CNI
minikube delete -p university-cluster
minikube start --profile university-cluster --nodes 3 --cni calico ...
```

---

## 2. Image Pull Configuration

### Scenario A — Local Minikube builds (default)

When images are built directly into Minikube's Docker daemon with
`./scripts/build-push-images.sh local`, no registry credentials are needed.

All custom image deployments use:
```yaml
imagePullPolicy: IfNotPresent
```

Kubernetes will use the image that is already present in the node's Docker cache.
**Do not set `imagePullPolicy: Always`** in this scenario — it will force a pull
from the registry and fail if the image is not public.

### Scenario B — Private registry (Docker Hub, GHCR, etc.)

When the team pushes images to a private registry, every namespace that pulls
those images needs a `regcred` imagePullSecret.

**Step 1 — Create the secret:**
```bash
export REGISTRY_USER=your-dockerhub-username
export REGISTRY_PASSWORD=your-access-token   # use an access token, not password
./scripts/setup-registry-secret.sh
```

The script creates the `regcred` secret in all three namespaces and patches
existing deployments to reference it automatically.

**Step 2 — Verify the secret exists:**
```bash
kubectl get secret regcred -n student-portal -o jsonpath='{.type}'
# Expected output: kubernetes.io/dockerconfigjson
```

**Step 3 — Change imagePullPolicy:**

Update each custom-image deployment to use `Always` (or keep `IfNotPresent`
if you tag properly):
```yaml
imagePullPolicy: IfNotPresent   # safe if version tags are unique
```

Avoid `latest` tag in production — it makes rollbacks and cache invalidation
unreliable.

### imagePullSecrets in manifests

If you want the secret baked into the manifest (instead of patched at runtime),
add this block to the pod spec of any deployment that pulls a private image:

```yaml
spec:
  imagePullSecrets:
  - name: regcred
  containers:
  - name: frontend
    image: universityproject/student-portal-frontend:1.0.0
    ...
```

Add it to: `student-portal/frontend.yaml`, `student-portal/backend.yaml`,
`moodle/app.yaml`, `library/frontend.yaml`, `library/backend.yaml`.

Database images (`postgres:15-alpine`, `mariadb:10.11`) are public — they
do not need `imagePullSecrets`.

---

## 3. Resource Requests & Limits Tuning

### Current baseline values

| Container | CPU request | CPU limit | Memory request | Memory limit |
|-----------|-------------|-----------|----------------|--------------|
| Frontend (nginx) | 50m | 100m | 64Mi | 128Mi |
| Backend (Django/Flask) | 100m | 300m | 128Mi | 256Mi |
| Moodle app | 200m | 1000m | 512Mi | 1Gi |
| PostgreSQL | 100m | 500m | 256Mi | 512Mi |
| MariaDB | 100m | 500m | 256Mi | 512Mi |

### How to read actual usage

After the cluster is running for a few minutes:

```bash
# Per-pod CPU and memory usage (requires metrics-server)
kubectl top pods -n student-portal
kubectl top pods -n moodle
kubectl top pods -n library

# Per-node usage
kubectl top nodes
```

### Tuning rules

**Requests** should reflect normal operating usage (P50).
Setting them too low causes the scheduler to over-pack nodes → OOMKilled pods.
Setting them too high causes unnecessary pending pods when nodes appear "full".

**Limits** should be 2–3× the request for stateless apps, and closer to 1.5×
for databases (databases self-manage their memory pool).

| Symptom | Diagnosis | Fix |
|---------|-----------|-----|
| Pod is `OOMKilled` | Memory limit too low | Increase `limits.memory` by 50% |
| Pod is `Pending` | Requests exceed node capacity | Lower `requests.cpu/memory` or add a node |
| High CPU throttling | CPU limit too low | Increase `limits.cpu` |
| Evicted pod | Node memory pressure | Lower all requests in that namespace |

### Checking ResourceQuota usage

```bash
kubectl describe resourcequota student-portal-quota -n student-portal
kubectl describe resourcequota moodle-quota          -n moodle
kubectl describe resourcequota library-quota         -n library
```

The output shows `Used` vs `Hard` for each resource. If `Used` approaches
`Hard`, either increase the quota or reduce the number of replicas.

### LimitRange effect

The `LimitRange` object in each namespace auto-injects default requests/limits
into any container that does not specify them. This prevents unbounded pods from
consuming node resources silently. Current defaults per namespace:

| Namespace | Default CPU request | Default memory request |
|-----------|--------------------|-----------------------|
| student-portal | 50m | 64Mi |
| moodle | 100m | 256Mi |
| library | 50m | 64Mi |

---

## Validation Workflow

Run these in order after applying all manifests:

```bash
# 1. Check pods and endpoints
./scripts/validate-endpoints.sh

# 2. Check networking, DNS, image pulls, and isolation
./scripts/validate-networking.sh
```

Both scripts exit with code `0` on full pass and `1` on any failure,
making them safe to use in CI pipelines later.
