# Rancher Governance – University Kubernetes Platform

## Overview

This document defines the governance model for the university Kubernetes platform.
It covers:

- How Rancher organises namespaces into Projects
- How Helm charts are registered in Rancher's Apps & Marketplace
- The resource quota and limit policy for every namespace, with rationale
- Operational procedures for deploying, upgrading, and rolling back charts
- RBAC and access-control summary

---

## 1. Rancher Project Structure

Rancher groups Kubernetes namespaces into **Projects**. All quota enforcement,
RBAC delegation, and workload visibility flow through this grouping.

```
university-cluster
│
├── Project: University Apps
│     ├── student-portal  (grades, courses, schedules)
│     ├── moodle          (LMS for course content and assignments)
│     └── library         (Library Management System)
│
└── Project: Infrastructure
      ├── cattle-system   (Rancher itself + cert-manager)
      ├── ingress-nginx   (Nginx Ingress Controller)
      └── monitoring      (Metrics Server, future Prometheus)
```

### Assigning namespaces in the Rancher UI

1. Log in as admin → **☰ → Cluster Management → university-cluster**
2. Go to **Projects/Namespaces**
3. Create project **University Apps** (if it does not exist)
4. For each of `student-portal`, `moodle`, `library`: click **⋮ → Move to Project** and
   select **University Apps**

### Assigning namespaces via kubectl

Each namespace carries a `field.cattle.io/projectId` annotation that Rancher reads.
The manifest `manifests/rancher-governance/cluster-repo.yaml` contains placeholder
annotations that must be updated with real IDs once the project is created.

Retrieve real IDs:
```bash
# After creating the project in Rancher UI, read the annotation from any namespace
kubectl get namespace student-portal \
  -o jsonpath='{.metadata.annotations.field\.cattle\.io/projectId}'
# Output format: c-xxxxx:p-yyyyy
```

---

## 2. Rancher Apps & Marketplace Workflow

The university Helm charts are registered as a **ClusterRepo** in Rancher so that
team members can deploy and upgrade them through the Rancher UI without using the
command line.

### How it works

```
helm package → local HTTP server → ClusterRepo CR → Rancher indexes charts
                                                          │
                                        Rancher UI  Apps → Charts → Install
                                                          │
                                        OR: helm-deploy.sh → Rancher tracks release
```

Rancher uses the `catalog.cattle.io/v1` API group. A `ClusterRepo` resource tells
Rancher where to fetch the Helm repository index. Rancher then surfaces the charts
in **Apps → Charts** inside the UI.

### Quick start

```bash
# 1. Run the full workflow (package + serve + register + deploy + validate)
./scripts/rancher-helm-workflow.sh --step all

# 2. Run individual steps
./scripts/rancher-helm-workflow.sh --step package    # build .tgz files
./scripts/rancher-helm-workflow.sh --step serve      # start http server on :8080
./scripts/rancher-helm-workflow.sh --step register   # apply ClusterRepo to cluster
./scripts/rancher-helm-workflow.sh --step deploy     # helm upgrade --install all
./scripts/rancher-helm-workflow.sh --step validate   # verify releases + print UI guide
./scripts/rancher-helm-workflow.sh --step stop       # stop chart server

# 3. API validation (requires a Rancher API token)
#    Create token: Rancher UI → ☰ → API Keys → Add Key
RANCHER_TOKEN=token-xxxxx ./scripts/rancher-helm-workflow.sh --step validate
```

### Deploying a chart from the Rancher UI

After the ClusterRepo is registered:

1. **Apps → Charts** → select `university-apps` repository
2. Click the chart (e.g. `student-portal`)
3. Click **Install** → choose the target namespace
4. Expand **Edit YAML** to override values (e.g. set real passwords)
5. Click **Install** — Rancher runs `helm upgrade --install` internally
6. Monitor the deployment at **Apps → Installed Apps**

### Upgrading a chart from the Rancher UI

1. **Apps → Installed Apps** → find the release → **⋮ → Upgrade**
2. Change the chart version or override values
3. Click **Upgrade** — Rancher creates a new Helm revision

### Rolling back from the Rancher UI

1. **Apps → Installed Apps** → find the release → **⋮ → Rollback**
2. Select the target revision from the list
3. Click **Rollback**

---

## 3. Resource Quota Policy

### Design principles

| Principle | Implementation |
|-----------|----------------|
| Every namespace has a hard cap | `ResourceQuota` in each Helm chart template |
| Every container has a default if omitted | `LimitRange` with `default` and `defaultRequest` |
| Databases are single-replica; capped accordingly | `strategy: Recreate` + conservative db limits |
| Moodle has more headroom than the other apps | PHP + Apache use significantly more memory |
| Quota numbers are derived from actual sum of requests + 20% headroom | See derivation table below |

### Namespace quotas

#### student-portal

Three workloads: nginx frontend, Django/Gunicorn backend, PostgreSQL.

| Component | CPU request | CPU limit | Memory request | Memory limit |
|-----------|-------------|-----------|----------------|--------------|
| frontend  | 50m         | 100m      | 64Mi           | 128Mi        |
| backend   | 100m        | 300m      | 128Mi          | 256Mi        |
| db        | 100m        | 500m      | 256Mi          | 512Mi        |
| **Sum**   | **250m**    | **900m**  | **448Mi**      | **896Mi**    |
| **Quota** | **500m**    | **1200m** | **1Gi**        | **2Gi**      |

The quota is roughly 2× the sum of requests. This allows one additional replica of
the backend before hitting the namespace ceiling, giving room for a rolling update
without manual quota changes.

#### moodle

Two workloads: PHP/Apache Moodle app, MariaDB.

| Component | CPU request | CPU limit | Memory request | Memory limit |
|-----------|-------------|-----------|----------------|--------------|
| app       | 200m        | 1000m     | 512Mi          | 1Gi          |
| db        | 100m        | 500m      | 256Mi          | 512Mi        |
| **Sum**   | **300m**    | **1500m** | **768Mi**      | **1.5Gi**    |
| **Quota** | **600m**    | **2500m** | **1500Mi**     | **3Gi**      |

Moodle's PHP-FPM/Apache stack can spike to 1 Gi of memory during cron jobs and
large file uploads. The higher CPU limit allows burst during Moodle's installation
phase (runs database migrations at startup).

#### library

Three workloads: nginx frontend, Flask/Gunicorn backend, PostgreSQL.
Identical in shape to student-portal; slightly smaller because the Library
backend does not run heavy ORM queries at scale.

| Component | CPU request | CPU limit | Memory request | Memory limit |
|-----------|-------------|-----------|----------------|--------------|
| frontend  | 50m         | 100m      | 64Mi           | 128Mi        |
| backend   | 100m        | 300m      | 128Mi          | 256Mi        |
| db        | 100m        | 500m      | 256Mi          | 512Mi        |
| **Sum**   | **250m**    | **900m**  | **448Mi**      | **896Mi**    |
| **Quota** | **500m**    | **1200m** | **1Gi**        | **2Gi**      |

### LimitRange configuration

`LimitRange` provides a safety net for pods deployed without explicit resource
declarations (e.g. ad-hoc debug pods, Jobs created by Moodle cron).

| Field | student-portal | moodle | library |
|-------|----------------|--------|---------|
| `default.cpu` | 200m | 500m | 300m |
| `default.memory` | 256Mi | 512Mi | 256Mi |
| `defaultRequest.cpu` | 50m | 100m | 100m |
| `defaultRequest.memory` | 64Mi | 256Mi | 128Mi |
| `max.cpu` | 1000m | 1500m | 500m |
| `max.memory` | 1Gi | 2Gi | 512Mi |
| `min.cpu` | 10m | 10m | 10m |
| `min.memory` | 16Mi | 32Mi | 32Mi |

**Why LimitRange defaults differ from the Deployment resource specs:**  
The Helm charts set explicit `resources:` on every container, so the LimitRange
defaults never apply to production pods. The defaults exist only as a guardrail for
any ad-hoc pods (e.g. `kubectl run debug-pod`) that omit resource declarations.

---

## 4. NetworkPolicy Summary

All three namespaces follow the same four-policy pattern:

| Policy | Selector | Effect |
|--------|----------|--------|
| `default-deny-ingress` | all pods | Blocks all inbound traffic by default |
| `allow-ingress-to-frontend` | `component: frontend` | Allows any source to reach port 80 |
| `allow-frontend-to-backend` | `component: backend` | Allows only frontend pods on the app port |
| `allow-backend-to-db` | `component: db` | Allows only backend pods on port 5432/3306 |

**Why default-deny:** A missing `default-deny` policy means a misconfigured pod
in any namespace can directly call the database. The deny rule forces every
traffic path to be explicitly declared and reviewed.

**Cross-namespace isolation:** No cross-namespace `from:` selectors exist in any
policy. A pod in `moodle` cannot reach the PostgreSQL instance in `student-portal`
even if it knows the service DNS name.

### Enabling / disabling via Helm

```bash
# Deploy with NetworkPolicy disabled (e.g., for quick smoke-testing)
helm upgrade --install student-portal ./helm-charts/student-portal \
  --namespace student-portal \
  --set networkPolicy.enabled=false

# Re-enable
helm upgrade student-portal ./helm-charts/student-portal \
  --namespace student-portal \
  --set networkPolicy.enabled=true
```

---

## 5. Operational Procedures

### Deploy all applications

```bash
# Full workflow: package → serve → register in Rancher → deploy → validate
./scripts/rancher-helm-workflow.sh --step all

# Deploy only (assumes charts already registered)
./scripts/helm-deploy.sh
```

### Deploy a single application

```bash
./scripts/helm-deploy.sh upgrade student-portal
./scripts/helm-deploy.sh upgrade moodle
./scripts/helm-deploy.sh upgrade library
```

### Override values at deploy time

```bash
helm upgrade --install student-portal ./helm-charts/student-portal \
  --namespace student-portal \
  --set secret.dbPassword="RealPassword123" \
  --set secret.secretKey="real-long-secret-key-here" \
  --set image.backend.tag="1.1.0"
```

For production, prefer a `values-prod.yaml` file over `--set` flags so overrides
are version-controlled:

```bash
helm upgrade --install student-portal ./helm-charts/student-portal \
  --namespace student-portal \
  -f helm-charts/student-portal/values.yaml \
  -f helm-charts/student-portal/values-prod.yaml
```

### Rollback

```bash
# Roll back to the previous Helm revision
./scripts/helm-deploy.sh rollback student-portal

# Roll back to a specific revision
helm rollback student-portal 2 --namespace student-portal --wait
```

### Inspect quota utilisation

```bash
# Full audit (apply + audit table + per-pod breakdown + LimitRanges)
./scripts/rancher-quota-enforce.sh

# Audit only (no changes made)
./scripts/rancher-quota-enforce.sh audit

# Re-apply quotas without redeploying the full chart
./scripts/rancher-quota-enforce.sh apply
```

### Raise a quota

Edit the relevant `values.yaml` and run a Helm upgrade:

```bash
# Example: raise moodle memory quota from 3Gi to 4Gi
helm upgrade moodle ./helm-charts/moodle \
  --namespace moodle \
  --reuse-values \
  --set resourceQuota.hard.limitsMemory=4Gi
```

Or edit `helm-charts/moodle/values.yaml` directly and run `./scripts/helm-deploy.sh upgrade moodle`.

---

## 6. RBAC Summary

| Member | Kubernetes role | Rancher UI role |
|--------|----------------|-----------------|
| Abdo   | cluster-admin  | Administrator   |
| Ridha  | cluster-admin  | Administrator   |
| Member3| view (read-only)| Standard User  |

ServiceAccounts and ClusterRoleBindings are defined in `manifests/rancher-rbac.yaml`
and applied by `scripts/rancher-share-access.sh`.

Team members use personal kubeconfigs generated by the same script:
```bash
export KUBECONFIG=/path/to/member-ridha.kubeconfig
kubectl get pods -A
```

---

## 7. Verification Checklist

Run this checklist after every deployment cycle:

- [ ] `./scripts/helm-validate.sh` passes with 0 failures
- [ ] `./scripts/helm-deploy.sh` completes without errors
- [ ] `./scripts/rancher-quota-enforce.sh audit` shows no ⚠ warnings
- [ ] All pods in `student-portal`, `moodle`, `library` are `Running` or `Completed`
- [ ] Rancher UI → Apps → Installed Apps shows all three releases as `deployed`
- [ ] Rancher UI → Cluster → Projects/Namespaces lists all three app namespaces
      under the **University Apps** project
- [ ] `./scripts/validate-networking.sh` passes (DNS + NetworkPolicy)
- [ ] `./scripts/validate-endpoints.sh` passes (HTTP health checks)
