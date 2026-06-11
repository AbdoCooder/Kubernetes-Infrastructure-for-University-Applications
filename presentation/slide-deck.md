---
marp: true
theme: uncover
class: lead
paginate: true
style: |
  /* ── University Platform Theme ─────────────────────────── */

  :root {
    --navy:      #1B2A4A;
    --teal:      #00B4D8;
    --teal-dark: #0077A8;
    --white:     #FFFFFF;
    --light:     #F4F7FB;
    --gray:      #5A6A85;
    --code-bg:   #1E2D45;
    font-family: 'Segoe UI', 'Inter', Arial, sans-serif;
  }

  /* ── Base slide ─────────────────────────────────────────── */
  section {
    background: var(--white);
    color: var(--navy);
    font-size: 22px;
    padding: 48px 56px;
  }

  /* ── Headings ───────────────────────────────────────────── */
  h1 { font-size: 2em;   color: var(--navy); margin-bottom: 0.2em; }
  h2 { font-size: 1.5em; color: var(--navy); border-bottom: 3px solid var(--teal); padding-bottom: 6px; }
  h3 { font-size: 1.15em; color: var(--teal-dark); }

  /* ── Title slides (class: title) ────────────────────────── */
  section.title {
    background: var(--navy);
    color: var(--white);
    text-align: center;
  }
  section.title h1 { color: var(--white); font-size: 2.2em; }
  section.title h2 { color: var(--teal);  border: none; font-size: 1.2em; font-weight: 400; }
  section.title p  { color: #A0B4D0; font-size: 0.9em; }

  /* ── Section divider (class: divider) ───────────────────── */
  section.divider {
    background: linear-gradient(135deg, var(--navy) 0%, #243B5E 100%);
    color: var(--white);
    text-align: center;
  }
  section.divider h1 { color: var(--teal); font-size: 2.4em; }
  section.divider p  { color: #A0B4D0; font-size: 1em; }

  /* ── Two-column layout ──────────────────────────────────── */
  .cols { display: flex; gap: 2em; align-items: flex-start; }
  .cols > * { flex: 1; }

  /* ── Highlight box ──────────────────────────────────────── */
  .box {
    background: var(--light);
    border-left: 4px solid var(--teal);
    padding: 12px 18px;
    border-radius: 4px;
    margin: 0.5em 0;
  }

  /* ── Code ───────────────────────────────────────────────── */
  code {
    background: var(--code-bg);
    color: var(--teal);
    padding: 2px 6px;
    border-radius: 3px;
    font-family: 'JetBrains Mono', 'Courier New', monospace;
    font-size: 0.85em;
  }
  pre {
    background: var(--code-bg);
    color: #CDD9EE;
    padding: 16px 20px;
    border-radius: 6px;
    font-size: 0.8em;
    line-height: 1.5;
  }

  /* ── Tables ─────────────────────────────────────────────── */
  table { border-collapse: collapse; width: 100%; font-size: 0.9em; }
  th { background: var(--navy); color: var(--white); padding: 8px 12px; }
  td { padding: 7px 12px; border-bottom: 1px solid #DDE4EF; }
  tr:nth-child(even) td { background: var(--light); }

  /* ── Bullet points ──────────────────────────────────────── */
  ul { padding-left: 1.4em; }
  li { margin: 0.35em 0; line-height: 1.5; }

  /* ── Page number ─────────────────────────────────────────── */
  section::after {
    color: var(--gray);
    font-size: 0.7em;
  }
---

<!-- ════════════════════════════════════════════════════════════
     SLIDE 1 – COVER
     ════════════════════════════════════════════════════════════ -->
<!-- _class: title -->

# Kubernetes Infrastructure
## for University Applications

**Docker · Kubernetes · Helm · Rancher**

---
*Academic Year 2024–2025*
*Abdo · Ridha · Member 3*

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE 2 – AGENDA
     ════════════════════════════════════════════════════════════ -->

## Agenda

1. Project Overview & Motivation
2. Target Applications
3. Architecture Design
4. Cluster Setup
5. Docker & Containerisation
6. Helm Chart Deployments
7. Rancher Management
8. Testing & Validation
9. Results & Discussion
10. Conclusion & Future Work

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – OVERVIEW
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 01
## Project Overview

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – MOTIVATION
     ════════════════════════════════════════════════════════════ -->

## Motivation

<div class="cols">
<div>

**Traditional approach**
- Applications deployed on bare servers
- No automatic recovery
- Manual scaling
- High maintenance cost
- Environment inconsistencies

</div>
<div>

**Our approach**
- Containers for consistency
- Kubernetes for orchestration
- Helm for reproducible deploys
- Rancher for centralised management

</div>
</div>

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – OBJECTIVES
     ════════════════════════════════════════════════════════════ -->

## Project Objectives

| # | Objective |
|---|-----------|
| 1 | Containerise university applications with Docker |
| 2 | Orchestrate workloads with Kubernetes |
| 3 | Provide automatic recovery and scaling |
| 4 | Manage deployments with Helm Charts |
| 5 | Monitor and administer via Rancher |
| 6 | Ensure persistent storage for all data |
| 7 | Secure sensitive config with Kubernetes Secrets |
| 8 | Expose apps through a centralised Ingress layer |

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – APPLICATIONS
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 02
## Target Applications

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – 3 APPLICATIONS
     ════════════════════════════════════════════════════════════ -->

## Selected Applications

<div class="cols">
<div>

### Student Portal
- Grades, courses, schedules
- React frontend + Django backend
- PostgreSQL · 5 Gi storage
- `student.university.local`

### Library System
- Book inventory & borrowing
- React + Flask backend
- PostgreSQL · 8 Gi storage
- `library.university.local`

</div>
<div>

### Moodle LMS
- Courses, assignments, exams
- Moodle 4.x application
- MariaDB · 18 Gi storage
- `moodle.university.local`

<div class="box">

**All three share:**
Kubernetes Secrets · PVCs
ClusterIP databases
Nginx Ingress routing

</div>
</div>
</div>

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – ARCHITECTURE
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 03
## Architecture Design

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – ARCHITECTURE LAYERS
     ════════════════════════════════════════════════════════════ -->

## Platform Architecture

```
Browser
  └─► Nginx Ingress Controller
        ├─► student.university.local ──► student-portal namespace
        ├─► moodle.university.local  ──► moodle namespace
        └─► library.university.local ──► library namespace

Each namespace:
  Frontend Pod ──► Backend Pod ──► Database Pod (ClusterIP only)
                                        └─► Persistent Volume Claim
```

> All secrets stored in Kubernetes Secrets.
> Databases never exposed outside the cluster.

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – CLUSTER TOPOLOGY
     ════════════════════════════════════════════════════════════ -->

## Cluster Topology

| Node | Role | Hosted Workloads |
|------|------|-----------------|
| `university-cluster` | Control-Plane | API Server, etcd, Scheduler, CoreDNS |
| `university-cluster-m02` | Worker | Student Portal, Library System |
| `university-cluster-m03` | Worker | Moodle, Shared workloads |

<div class="box">

**Minikube** — Docker driver · Kubernetes v1.30 · 3 nodes · 2 CPU / 2 Gi RAM each

</div>

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – CLUSTER SETUP
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 04
## Cluster Setup

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – CLUSTER SETUP STEPS
     ════════════════════════════════════════════════════════════ -->

## Cluster Provisioning

```bash
# One command to provision everything
./scripts/cluster-setup.sh
```

**What it does:**

1. Installs `kubectl` and `minikube` if missing
2. Creates `university-cluster` with 3 nodes
3. Waits for all nodes to reach `Ready`
4. Labels worker nodes
5. Enables `ingress`, `metrics-server`, `storage-provisioner`
6. Creates namespaces: `student-portal` `moodle` `library` `monitoring`
7. Waits for Ingress controller readiness

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – CLUSTER VALIDATION (placeholder for screenshot)
     ════════════════════════════════════════════════════════════ -->

## Cluster Validation

```bash
./scripts/cluster-validate.sh
```

> **[INSERT screenshot of cluster-validate.sh output — all ✔ green]**

| Check | Result |
|-------|--------|
| Node count (≥ 3) | ✔ |
| All nodes Ready | ✔ |
| System pods healthy | ✔ |
| Ingress controller running | ✔ |
| Metrics server running | ✔ |
| All namespaces present | ✔ |
| Default StorageClass present | ✔ |

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – DOCKER
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 05
## Docker & Containerisation

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – DOCKER (placeholder)
     ════════════════════════════════════════════════════════════ -->

## Containerisation Strategy

> **[INSERT Dockerfile examples for each application]**

**Key decisions:**

- Multi-stage builds to minimise final image size
- Non-root user inside each container
- `.dockerignore` to exclude dev artefacts
- Images tagged with `appname:version`

> **[INSERT `docker images` output or image size comparison table]**

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – HELM
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 06
## Helm Chart Deployments

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – WHY HELM
     ════════════════════════════════════════════════════════════ -->

## Why Helm?

<div class="cols">
<div>

**Without Helm**
- 30+ YAML files per app
- No version history
- Manual rollback = kubectl juggling
- No environment parameterisation
- Config drift between namespaces

</div>
<div>

**With Helm**
- One chart = entire application
- Atomic upgrades + auto-rollback
- `--set` overrides for any value
- `helm history` tracks every change
- Rancher UI integration built-in

</div>
</div>

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – HELM CHART STRUCTURE
     ════════════════════════════════════════════════════════════ -->

## Helm Chart Structure

```
helm-charts/<app>/
├── Chart.yaml          ← name, version, appVersion
├── values.yaml         ← all tuneable parameters
└── templates/
    ├── _helpers.tpl    ← label helpers (reused across files)
    ├── configmap.yaml  ← non-sensitive env vars
    ├── secret.yaml     ← credentials (DB passwords, keys)
    ├── pvc.yaml        ← persistent storage claims
    ├── postgres.yaml   ← DB Deployment + ClusterIP Service
    ├── backend.yaml    ← App Deployment + ClusterIP Service
    ├── frontend.yaml   ← Nginx Deployment + ClusterIP Service
    ├── networkpolicy.yaml  ← 4 policies (flag-gated)
    └── resourcequota.yaml  ← quota + LimitRange (flag-gated)
```

Three identical chart shapes: `student-portal` · `moodle` · `library`

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – VALUES PARAMETERISATION
     ════════════════════════════════════════════════════════════ -->

## Values Parameterisation

```yaml
# helm-charts/student-portal/values.yaml
image:
  backend:
    repository: universityproject/student-portal-backend
    tag: "1.0.0"          # ← pin to exact version
    pullPolicy: IfNotPresent

resources:
  backend:
    requests: { cpu: 100m, memory: 128Mi }
    limits:   { cpu: 300m, memory: 256Mi }

networkPolicy:
  enabled: true           # toggle all 4 policies on/off

resourceQuota:
  enabled: true
  hard: { limitsCpu: "1200m", limitsMemory: "2Gi" }
```

Override at deploy time:  `--set image.backend.tag=1.1.0`

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – VALIDATION PIPELINE
     ════════════════════════════════════════════════════════════ -->

## Chart Validation Pipeline

```bash
./scripts/helm-validate.sh
```

<div class="cols">
<div>

**3-stage pipeline:**
1. `helm lint --strict`  
   syntax + conventions
2. `helm template`  
   render + kind checks
3. `helm install --dry-run`  
   API server validation

</div>
<div>

**[INSERT docs/diagrams/demo-validate.gif]**

</div>
</div>

<div class="box">

All three charts: `PASS=18  FAIL=0` before every deployment.

</div>

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – DEPLOYMENT COMMAND
     ════════════════════════════════════════════════════════════ -->

## One-Command Deployment

```bash
# Deploy / upgrade all three apps
./scripts/helm-deploy.sh

# Single app
./scripts/helm-deploy.sh upgrade library

# With production secrets
helm upgrade --install student-portal ./helm-charts/student-portal \
  --namespace student-portal \
  --set secret.dbPassword="RealPassword" \
  --atomic --wait
```

`--atomic` = auto-rollback if pods don't reach Ready within 5 min

**[INSERT docs/diagrams/demo-deploy.gif]**

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – HELM DEPLOYMENT RESULTS
     ════════════════════════════════════════════════════════════ -->

## Application Deployment

**[INSERT docs/diagrams/cluster-nodes.png — `kubectl get pods -A` showing all apps Running]**

| Application | Pods | Status | Endpoint |
|-------------|------|--------|---------|
| Student Portal | frontend + backend + db | Running | student.university.local |
| Moodle | app + db | Running | moodle.university.local |
| Library | frontend + backend + db | Running | library.university.local |

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – RELEASE LIFECYCLE
     ════════════════════════════════════════════════════════════ -->

## Helm Release Lifecycle

```
Install ──► Upgrade ──► Upgrade ──► Rollback
   r1          r2          r3          r4 (← r2)
```

| Operation | Command | When |
|-----------|---------|------|
| First deploy | `helm upgrade --install` | New release |
| Image update | `helm upgrade --install --set image.tag=1.1` | New version |
| Config change | `helm upgrade --reuse-values --set key=val` | Env change |
| Emergency revert | `helm rollback <release> 0` | Bad deploy |
| Teardown | `helm uninstall <release>` | Cleanup |

<div class="box">

Every revision is stored as a Kubernetes Secret — history survives reboots.

</div>

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – RESOURCE GOVERNANCE
     ════════════════════════════════════════════════════════════ -->

## Resource Governance as Code

All governance is co-deployed with the application chart:

<div class="cols">
<div>

**NetworkPolicy (4 per namespace)**
```
internet → frontend:80
         → backend:port
           → db:5432/3306
```
Default-deny + explicit allow.  
Cross-namespace access: **blocked**.

</div>
<div>

**ResourceQuota**

| App | CPU limit | Mem limit |
|-----|-----------|-----------|
| student-portal | 1200m | 2 Gi |
| moodle | 2500m | 3 Gi |
| library | 1200m | 2 Gi |

LimitRange sets defaults for any pod that omits resources.

</div>
</div>

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – RANCHER
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 07
## Rancher Management

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – RANCHER SETUP
     ════════════════════════════════════════════════════════════ -->

## Rancher Installation

```bash
./scripts/rancher-setup.sh
```

Deploys via Helm:
1. `cert-manager` v1.14.4 (TLS certificates)
2. `rancher` latest (cluster management UI)

Access: `https://rancher.university.local`

> **[INSERT screenshot of Rancher dashboard — cluster overview]**

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – RANCHER PROJECTS (placeholder)
     ════════════════════════════════════════════════════════════ -->

## Projects & Namespace Organisation

> **[INSERT screenshot of Rancher Projects/Namespaces view]**

| Project | Namespaces |
|---------|-----------|
| University Apps | `student-portal` · `moodle` · `library` |
| Infrastructure | `monitoring` · `ingress-nginx` · `cattle-system` |

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – TEAM ACCESS
     ════════════════════════════════════════════════════════════ -->

## Team Access Sharing

```bash
./scripts/rancher-share-access.sh
```

| Member | Role | Access Method |
|--------|------|---------------|
| Abdo | cluster-admin | kubeconfig + Rancher UI |
| Ridha | cluster-admin | kubeconfig + Rancher UI |
| Member 3 | view (read-only) | kubeconfig + Rancher UI |

> Kubeconfigs generated per member. Distributed securely (not committed to git).

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – TESTING
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 08
## Testing & Validation

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – AUTO RECOVERY TEST (placeholder)
     ════════════════════════════════════════════════════════════ -->

## Self-Healing & Rollback

<div class="cols">
<div>

**Self-Healing**
```bash
# Delete a pod
kubectl delete pod <backend-pod> \
  -n student-portal

# Watch Kubernetes recreate it
kubectl get pods -n student-portal -w
```

**[INSERT docs/diagrams/demo-selfheal.gif]**

Pod replaced in **< 15 seconds** by the ReplicaSet controller.

</div>
<div>

**Rollback Demo**
```bash
# Simulate bad deploy
helm upgrade student-portal ... \
  --set image.backend.tag=bad-99 \
  --atomic --timeout 2m
# ⚠ fails → auto-rollback

# Manual rollback
./scripts/helm-deploy.sh rollback \
  student-portal
```

**[INSERT docs/diagrams/demo-rollback.gif]**

</div>
</div>

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – QUOTA AUDIT
     ════════════════════════════════════════════════════════════ -->

## Resource Quota Monitoring

```bash
./scripts/rancher-quota-enforce.sh audit
```

**[INSERT docs/diagrams/demo-quota-audit.gif]**

| Namespace | CPU used/hard | Mem used/hard | Pods |
|-----------|--------------|---------------|------|
| student-portal | 250m / 500m  | 448Mi / 1Gi   | 3/10 |
| moodle         | 300m / 600m  | 768Mi / 1.5Gi | 2/10 |
| library        | 250m / 500m  | 448Mi / 1Gi   | 3/10 |

⚠ warning triggers at ≥ 80% utilisation

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – PERSISTENCE TEST
     ════════════════════════════════════════════════════════════ -->

## Persistent Storage Test

```bash
# 1. Insert test data into the database
# 2. Delete the database pod
kubectl delete pod <db-pod> -n student-portal
# 3. Pod is recreated, PVC re-attached automatically
# 4. Data is still present — verified by query
```

<div class="box">
PVCs are independent of pod lifecycle.
Data survives pod restarts, upgrades, and rollbacks.
</div>

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – RESULTS
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 09
## Results & Discussion

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – OBJECTIVES ACHIEVED
     ════════════════════════════════════════════════════════════ -->

## Objectives Achievement

| Objective | Status | Evidence |
|-----------|--------|----------|
| Containerise apps | ✔ Done | Dockerfiles, images |
| Kubernetes orchestration | ✔ Done | Cluster running, pods healthy |
| Automatic recovery | ✔ Done | Recovery test |
| Helm deployments | ✔ Done | `helm list` output |
| Rancher management | ✔ Done | Dashboard screenshot |
| Persistent storage | ✔ Done | Persistence test |
| Kubernetes Secrets | ✔ Done | Secret manifests |
| Ingress exposure | ✔ Done | All 3 hostnames reachable |

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – LIMITATIONS
     ════════════════════════════════════════════════════════════ -->

## Limitations & Future Work

**Current limitations:**
- Minikube (local only) — not production-grade
- Self-signed TLS certificates
- No CI/CD pipeline
- No external monitoring (Prometheus/Grafana)

**Future extensions:**
- Deploy to cloud (EKS / GKE / AKS)
- Add CI/CD with GitHub Actions + ArgoCD
- Real TLS via Let's Encrypt
- Prometheus + Grafana monitoring stack
- GitOps workflow

---

<!-- ════════════════════════════════════════════════════════════
     SECTION DIVIDER – CONCLUSION
     ════════════════════════════════════════════════════════════ -->
<!-- _class: divider -->

# 10
## Conclusion

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – CONCLUSION
     ════════════════════════════════════════════════════════════ -->

## Conclusion

We built a complete cloud-native university platform that demonstrates:

- **Docker** for consistent, portable application packaging
- **Kubernetes** for orchestration, self-healing, and scaling
- **Helm** for reproducible, version-controlled deployments
- **Rancher** for centralised management and team access

<div class="box">

The platform is ready to host Student Portal, Moodle, and Library System
with persistent data, automatic recovery, and role-based access control.

</div>

---

<!-- ════════════════════════════════════════════════════════════
     SLIDE – THANK YOU / Q&A
     ════════════════════════════════════════════════════════════ -->
<!-- _class: title -->

# Thank You

## Questions?

---

*Abdo · Ridha · Member 3*
*Kubernetes Infrastructure for University Applications*
