# Chapter 6 – Helm Chart Development and Deployment Automation

> **Status:** Complete and review-ready (M3).
> All `[INSERT ...]` markers must be replaced with actual screenshots or
> terminal output before final submission. Refer to `docs/demo-assets.md`
> for the exact commands that produce each piece of evidence.

---

## 5.3 Helm Chart Development

### 5.3.1 Overview

Managing a multi-application Kubernetes platform through raw YAML manifests
quickly becomes impractical. A change as simple as renaming a release or
adjusting a memory limit requires editing multiple files simultaneously, with no
mechanism to track which version of the configuration is currently deployed or
to reverse a change safely. Helm solves this by treating a group of Kubernetes
manifests as a **chart** — a versioned, parameterisable package — and by
maintaining a **release** history that enables atomic upgrades and one-command
rollbacks.

Helm was chosen as the deployment automation layer for the university platform
for three reasons. First, it is the de facto standard for Kubernetes application
packaging: virtually every open-source application (cert-manager, Rancher,
Nginx Ingress Controller) publishes an official Helm chart, making the tooling
familiar. Second, Helm's template engine allows all environment-specific values
(image tags, database passwords, storage sizes, resource quotas) to be separated
from the structural manifest definitions, so the same chart can be deployed to a
development namespace and a staging namespace by simply supplying different
`values.yaml` files. Third, Helm's atomic upgrade mode rolls back automatically
on failure, which eliminates the category of deployment errors where a partial
update leaves the cluster in an inconsistent state.

Three Helm charts were developed for this project, one per application:

| Chart | Namespace | Templates | Kubernetes Resources |
|-------|-----------|-----------|----------------------|
| `student-portal` | `student-portal` | 9 | Deployment ×3, Service ×3, ConfigMap, Secret, PVC, NetworkPolicy ×4, ResourceQuota, LimitRange |
| `moodle` | `moodle` | 8 | Deployment ×2, Service ×2, ConfigMap, Secret, PVC ×2, NetworkPolicy ×4, ResourceQuota, LimitRange |
| `library` | `library` | 9 | Deployment ×3, Service ×3, ConfigMap, Secret, PVC ×2, NetworkPolicy ×4, ResourceQuota, LimitRange |

`[INSERT Figure 6.1 – Directory tree of helm-charts/ showing all three chart directories with their templates]`

---

### 5.3.2 Chart Structure and Organisation

Each chart follows the standard Helm v3 layout:

```
helm-charts/<app>/
├── Chart.yaml          # chart metadata: name, version, appVersion
├── values.yaml         # default configuration values
└── templates/
    ├── _helpers.tpl    # named template definitions (labels, helpers)
    ├── configmap.yaml  # non-sensitive environment variables
    ├── secret.yaml     # sensitive credentials
    ├── pvc.yaml        # PersistentVolumeClaims
    ├── postgres.yaml   # DB Deployment + ClusterIP Service
    ├── backend.yaml    # App Deployment + ClusterIP Service
    ├── frontend.yaml   # Frontend Deployment + ClusterIP Service
    ├── networkpolicy.yaml  # NetworkPolicy objects (gated by flag)
    └── resourcequota.yaml  # ResourceQuota + LimitRange (gated by flag)
```

*Listing 6.1 – Helm chart directory layout (student-portal shown; moodle and library are identical in structure)*

The `Chart.yaml` file records the chart API version (`v2`, required for Helm 3),
the chart name and description, the chart version (incremented with each chart
change), and the `appVersion` (the version of the application the chart deploys).
Keeping these two version fields separate allows the chart packaging to be updated
independently of the application image tag.

```yaml
apiVersion: v2
name: student-portal
description: Student Portal – grades, courses, and schedules web application
type: application
version: 1.0.0
appVersion: "1.0.0"
```

*Listing 6.2 – student-portal Chart.yaml*

---

### 5.3.3 The `_helpers.tpl` Pattern

Helm's `_helpers.tpl` file defines named templates that are reused across all
template files in the chart. This avoids duplication of label sets and name
construction logic, which would otherwise need to be kept in sync manually
across every template file.

The following named templates are defined in every chart:

| Template | Returns | Used in |
|----------|---------|---------|
| `<app>.name` | Chart name | All label sets |
| `<app>.labels` | Full Kubernetes label set with Helm metadata | All resources |
| `<app>.selectorLabels` | Minimal labels for `matchLabels` selectors | Deployments, Services, NetworkPolicies |
| `<app>.configName` | `{{ .Release.Name }}-config` | ConfigMapRef in Deployments |
| `<app>.secretName` | `{{ .Release.Name }}-secret` | SecretKeyRef in Deployments |
| `<app>.dbHost` | `{{ .Release.Name }}-db-svc` | ConfigMap DB_HOST value |

The selector label pattern is particularly important. Kubernetes requires that
`spec.selector.matchLabels` in a Deployment is immutable after creation.
If the selector label logic were inline in the template, any change to the helper
would produce a selector mismatch error on upgrade. Centralising the logic in
`_helpers.tpl` and never changing the selector template after initial deployment
avoids this error class.

```
{{- define "student-portal.selectorLabels" -}}
app.kubernetes.io/name: {{ include "student-portal.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}
```

*Listing 6.3 – selectorLabels helper, identical across all three charts*

---

### 5.3.4 Values Parameterisation Strategy

All environment-specific configuration is expressed through `values.yaml`. The
file is organised into six top-level sections:

**`replicaCount`** — controls the number of replicas for the frontend and backend
Deployments independently. The database is always single-replica (enforced by
`strategy: Recreate`) and is therefore not parameterised here.

**`image`** — one sub-key per component (`frontend`, `backend`, `db` or `app`),
each containing `repository`, `tag`, and `pullPolicy`. Pinning the tag to a
specific semantic version ensures that a Helm upgrade only changes the image if
the operator explicitly updates `values.yaml`, preventing accidental image drift.
`pullPolicy: IfNotPresent` is used throughout because all images are built and
loaded into the Minikube node's local image cache.

**`config`** — non-sensitive environment variables that are surfaced through a
Kubernetes ConfigMap. Values such as database name, Flask environment, CORS
origins, and application hostname belong here.

**`secret`** — sensitive credentials (database passwords, secret keys, admin
passwords). Every value in this section is prefilled with a `ChangeMe@...`
placeholder that must be overridden before deployment. Because `values.yaml` is
version-controlled, production secrets should be supplied via `--set` flags or a
separate `values-prod.yaml` file that is excluded from git via `.gitignore`.

**`persistence`** — PVC size, access mode, and optional `storageClass` for each
storage volume. Leaving `storageClass` empty causes Kubernetes to use the
cluster-default storage class (the Minikube `standard` hostPath provisioner).

**`resources`** — CPU and memory requests and limits for each component. These
values feed directly into the Deployment resource specifications and are also
used to derive the namespace-level `ResourceQuota` values.

**`networkPolicy` and `resourceQuota`** — boolean `enabled` flags. Setting
`networkPolicy.enabled: false` omits all four NetworkPolicy objects from the
rendered manifests, which is useful during initial smoke-testing when policy
debugging would add friction. The flags are independent, so quotas can be
enforced without NetworkPolicy, or vice versa.

```yaml
# Excerpt: student-portal/values.yaml
image:
  backend:
    repository: universityproject/student-portal-backend
    tag: "1.0.0"
    pullPolicy: IfNotPresent

secret:
  dbPassword: "ChangeMe@StudentPortal2025"
  secretKey:  "change-this-to-a-long-random-django-secret-key"

resourceQuota:
  enabled: true
  hard:
    requestsCpu: "500m"
    limitsCpu:   "1200m"
    requestsMemory: "1Gi"
    limitsMemory:   "2Gi"
    pods: "10"
    pvcs: "5"
```

*Listing 6.4 – Key sections of student-portal values.yaml (abridged)*

`[INSERT Figure 6.2 – side-by-side diff: raw manifest vs. Helm-rendered output showing how {{ .Values.image.backend.tag }} is resolved]`

---

### 5.3.5 Configuration and Secret Separation

Each Deployment mounts configuration from two Kubernetes objects: a ConfigMap
for non-sensitive data and a Secret for credentials. The ConfigMap is consumed
via an `envFrom.configMapRef` block, which injects all keys as environment
variables at once. Individual Secret keys are injected with `secretKeyRef` entries
so the application receives them as standard environment variables without any
changes to the application code.

```yaml
envFrom:
- configMapRef:
    name: {{ include "student-portal.configName" . }}
env:
- name: DB_PASSWORD
  valueFrom:
    secretKeyRef:
      name: {{ include "student-portal.secretName" . }}
      key: DB_PASSWORD
```

*Listing 6.5 – Environment variable injection pattern in backend Deployment template*

This separation satisfies the Twelve-Factor App principle of storing configuration
in the environment. It also means that a secret rotation — changing only the
database password, for instance — requires a Helm upgrade that modifies only the
Secret object and triggers a rolling restart of the backend, without touching the
image or any other resource.

---

### 5.3.6 Database Deployment Strategy

Database Deployments use `strategy: Recreate` instead of the default
`RollingUpdate`. This is required because all database PVCs use
`accessMode: ReadWriteOnce`, which means the persistent volume can be mounted by
at most one node at a time. A RollingUpdate would attempt to start the new
database pod before terminating the old one, which would either block (the PV
is already bound) or fail (two pods cannot hold a `ReadWriteOnce` PV
simultaneously). `Recreate` terminates the old pod first, releases the PV, and
then starts the new pod. The trade-off is a brief write outage during database
upgrades, which is acceptable for a university platform of this scale.

Application (frontend and backend) Deployments use `RollingUpdate` with
`maxUnavailable: 0` and `maxSurge: 1`. This guarantees zero downtime during
application upgrades: the new pod must pass its readiness probe before the old
pod is terminated.

---

### 5.3.7 Resource Governance as Code

All resource governance objects are co-located in the Helm chart templates and
gated by values flags, ensuring that governance is versioned alongside the
application manifests it governs.

**NetworkPolicy (four policies per namespace):**

The pattern establishes a default-deny posture and then carves out exactly three
traffic corridors:

```
internet  →  frontend:80  →  backend:port  →  db:5432/3306
```

Nothing else is permitted. A pod in `student-portal` cannot initiate a connection
to anything inside `moodle`, even though both namespaces exist on the same
cluster. The four policies are always applied together; splitting them would leave
the namespace unprotected if one were accidentally omitted.

**ResourceQuota + LimitRange:**

Each namespace has one `ResourceQuota` that caps the total CPU and memory the
namespace can consume across all pods, and one `LimitRange` that sets default
requests and limits for any container that omits them. The quota values were
derived by summing the individual container requests and limits and multiplying
by 1.5–2× to leave headroom for one additional replica during rolling updates.

Moodle's namespace quota is higher than the other two because PHP-FPM and Apache
consume significantly more memory per request than a Python Gunicorn worker. The
Moodle app's memory limit (1 Gi) is double that of the Django or Flask backends
(256–512 Mi).

`[INSERT Figure 6.3 – rancher-quota-enforce.sh audit output showing utilisation table across all three namespaces]`

---

### 5.3.8 Chart Validation Workflow

Before any deployment, all charts are validated through a three-stage pipeline
implemented in `scripts/helm-validate.sh`:

**Stage 1 – `helm lint --strict`:** Checks YAML syntax, template rendering, and
common Helm chart conventions. The `--strict` flag promotes warnings to errors,
ensuring the chart is fully conformant. A chart with broken template logic fails
here before any cluster interaction occurs.

**Stage 2 – `helm template`:** Renders the full manifest set client-side without
contacting the cluster. The rendered output is inspected to verify that all
expected `kind:` values are present (`Deployment`, `Service`, `ConfigMap`,
`Secret`, `PersistentVolumeClaim`, `NetworkPolicy`). This catches cases where a
template is syntactically valid but logically incomplete — for example, a
missing PVC that would cause the database pod to fail at runtime.

**Stage 3 – `helm upgrade --install --dry-run`:** Sends the rendered manifests to
the Kubernetes API server for validation without applying them. The API server
applies admission webhooks, schema validation, and RBAC checks. If a resource
definition is structurally invalid or prohibited by policy, it fails here.

```bash
# Run the full validation pipeline against all three charts
./scripts/helm-validate.sh

# Validate a single chart
./scripts/helm-validate.sh student-portal
```

`[INSERT Figure 6.4 – helm-validate.sh output showing PASS counts for all three charts]`

---

## 5.4 Deployment Automation

### 5.4.1 The Release Lifecycle

A Helm **release** is a named instance of a chart deployed to a specific
namespace. Helm stores release state as a Secret in the target namespace
(label `owner=helm`), creating a new Secret for each revision. This means the
release history is stored inside the cluster itself — no external database is
required — and survives cluster restarts.

The release lifecycle for this platform follows four operations:

**Install (first deployment):**
```bash
helm upgrade --install student-portal ./helm-charts/student-portal \
  --namespace student-portal \
  --atomic --wait --timeout 5m
```

The `--atomic` flag causes Helm to roll back automatically if the release fails
to reach the `deployed` state within the timeout. The `--wait` flag means Helm
blocks until all pods pass their readiness probes. Together these flags ensure
that the `helm` command exits non-zero on a failed deployment, making it safe
to use in CI pipelines.

**Upgrade (new image tag or config change):**
The same `helm upgrade --install` command is used. Helm computes a diff between
the current rendered manifests and the desired state, applies only the changed
resources, and creates revision N+1 in the release history.

**Rollback (revert to previous revision):**
```bash
helm rollback student-portal 0 --namespace student-portal --wait
```

Revision `0` means "the previous revision". Helm re-applies the manifests from
that revision and creates a new revision record marked as a rollback. The
`--wait` flag blocks until the rolled-back pods are ready.

**Uninstall (teardown):**
```bash
helm uninstall student-portal --namespace student-portal
```

Removes all resources created by the chart. PVCs are not deleted by default,
preserving persistent data. To remove PVCs as well, delete them separately with
`kubectl delete pvc -n student-portal --all`.

---

### 5.4.2 Automated Deployment Script

The `scripts/helm-deploy.sh` script wraps the Helm lifecycle commands and adds
namespace creation, linting, and a summary table:

```bash
# Deploy / upgrade all three applications
./scripts/helm-deploy.sh

# Deploy a single application
./scripts/helm-deploy.sh upgrade library

# Roll back the moodle release
./scripts/helm-deploy.sh rollback moodle

# Uninstall student-portal
./scripts/helm-deploy.sh uninstall student-portal
```

The script performs three actions beyond a bare `helm upgrade --install`:

1. **Namespace check:** creates the target namespace if it does not exist, so the
   script is idempotent on a fresh cluster.
2. **Pre-deploy lint:** runs `helm lint` to catch chart errors before the API
   server sees the manifests.
3. **Post-deploy summary table:** queries `helm status` for each release and
   prints a formatted table of release name, namespace, and status.

`[INSERT Figure 6.5 – helm-deploy.sh terminal output showing all three charts deployed with status: deployed]`

---

### 5.4.3 Rancher Apps and Marketplace Integration

Rancher's Apps and Marketplace feature provides a graphical interface for
managing Helm releases. It reads from **ClusterRepo** resources
(`catalog.cattle.io/v1`) that point to Helm chart repositories, and renders the
charts as installable applications in the UI.

For the university platform, the local chart repository workflow is:

```
helm package →  /tmp/university-chart-repo/
helm repo index
python3 -m http.server 8080           ← accessible as host.minikube.internal:8080
kubectl apply -f cluster-repo.yaml    ← ClusterRepo CR
Rancher syncs index → Apps → Charts   ← university-apps appears
```

This workflow is fully automated by `scripts/rancher-helm-workflow.sh`:

```bash
# Full pipeline: package, serve, register in Rancher, deploy, validate
./scripts/rancher-helm-workflow.sh --step all

# Register only (charts already packaged and server already running)
./scripts/rancher-helm-workflow.sh --step register

# Validate that releases appear in Rancher
RANCHER_TOKEN=token-xxxxx ./scripts/rancher-helm-workflow.sh --step validate
```

Once registered, team members can install, upgrade, and monitor releases through
the Rancher UI at `https://rancher.university.local` without using the command
line. All Helm operations performed through the UI are reflected in the same
release history that `helm history` reports, because Rancher calls the Helm API
internally.

`[INSERT Figure 6.6 – Rancher UI: Apps → Charts showing the university-apps repository and the three chart tiles]`

`[INSERT Figure 6.7 – Rancher UI: Apps → Installed Apps showing all three releases in deployed state]`

---

### 5.4.4 Release Process

The end-to-end release process for deploying a new version of any application
to the university cluster is:

| Step | Action | Command / Location |
|------|--------|--------------------|
| 1 | Build the new Docker image | `scripts/build-push-images.sh` |
| 2 | Update the image tag in `values.yaml` | `helm-charts/<app>/values.yaml` → `image.<component>.tag` |
| 3 | Validate the chart | `scripts/helm-validate.sh <app>` |
| 4 | Deploy to cluster | `scripts/helm-deploy.sh upgrade <app>` |
| 5 | Verify pods are Running | `kubectl get pods -n <namespace>` |
| 6 | Run endpoint checks | `scripts/validate-endpoints.sh` |
| 7 | Check quota utilisation | `scripts/rancher-quota-enforce.sh audit` |
| 8 | Verify in Rancher UI | Apps → Installed Apps → confirm status |
| 9 | Tag git commit with release version | `git tag v1.x.x -m "Release 1.x.x"` |

If step 4 fails, `helm-deploy.sh` uses `--atomic`, so the cluster automatically
reverts to the previous revision. A manual rollback can be triggered at any time
with step 4a:

| Step 4a | Emergency rollback | `scripts/helm-deploy.sh rollback <app>` |

The nine-step process ensures that every release is validated before it reaches
the cluster, every deployment is tracked by Helm's release history, and every
change can be reversed in under thirty seconds.

---

### 5.4.5 Quota Enforcement Workflow

Resource quotas are co-deployed with the application charts, so they are always
in sync with the application configuration. A dedicated audit script monitors
actual utilisation against the declared limits:

```bash
# Apply quotas (idempotent, renders from Helm chart values)
./scripts/rancher-quota-enforce.sh apply

# Audit utilisation across all three namespaces
./scripts/rancher-quota-enforce.sh audit

# Show per-pod resource declarations and live usage
./scripts/rancher-quota-enforce.sh pods
```

The audit step prints a table of every quota dimension (CPU requests, CPU limits,
memory requests, memory limits, pod count, PVC count) with the current utilisation
percentage. Any dimension above 80% is flagged with a ⚠ warning so the operator
can raise the quota before the namespace becomes saturated.

`[INSERT Figure 6.8 – rancher-quota-enforce.sh pods output showing per-container CPU and memory declarations for all three namespaces]`

---

## 5.4.6 Evidence Summary

The following table maps each major automation deliverable to the file that
implements it and the evidence item that demonstrates it working:

| Deliverable | File | Evidence |
|-------------|------|----------|
| Chart lint + template validation | `scripts/helm-validate.sh` | Figure 6.4 |
| Helm install / upgrade / rollback | `scripts/helm-deploy.sh` | Figure 6.5 |
| Rancher ClusterRepo registration | `manifests/rancher-governance/cluster-repo.yaml` | Figure 6.6 |
| Rancher full workflow automation | `scripts/rancher-helm-workflow.sh` | Figure 6.7 |
| Quota application + audit | `scripts/rancher-quota-enforce.sh` | Figures 6.3, 6.8 |
| Release process documentation | `docs/rancher-governance.md` | — |
| Helm chart for student-portal | `helm-charts/student-portal/` | `helm list -n student-portal` |
| Helm chart for moodle | `helm-charts/moodle/` | `helm list -n moodle` |
| Helm chart for library | `helm-charts/library/` | `helm list -n library` |

---

> **Review gate:** Before supervisor submission, all `[INSERT Figure X.X]`
> markers in this chapter must be replaced with actual screenshots or terminal
> output. Refer to `docs/demo-assets.md` for exact capture instructions.
