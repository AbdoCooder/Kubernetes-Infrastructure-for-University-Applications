# M4 – Security Controls: RBAC, Pod Security & Image Scanning

**Milestone:** M4 – Advanced Features (Issue #18)
**Status:** Complete
**Goal:** Harden cluster security posture with least-privilege access, secure pod specs, and pre-push vulnerability scanning.

---

## 1. RBAC Roles

### Role Matrix

| Role | Who | Permissions |
|---|---|---|
| `cluster-admin` | team-abdo, team-ridha | Full cluster access (from M1) |
| `view` (cluster) | team-member3 | Read-only across all namespaces (from M1) |
| `app-operator` (per ns) | team-abdo, team-ridha | Manage deployments, exec into pods — no secrets/policies |
| `app-viewer` (per ns) | team-member3 | Read pods, logs, services, ingresses |
| `ci-deployer` (per ns) | CI pipeline SA | Patch deployments only (image updates) |

### app-operator permissions
```
pods, pods/log, services, endpoints, configmaps, pvcs → get, list, watch
pods/exec → create
deployments, replicasets → get, list, watch, update, patch
ingresses → get, list, watch
```
Explicitly **denied**: secrets, networkpolicies, roles, clusterroles, namespaces.

### ci-deployer permissions (CI/CD ServiceAccount)
```
deployments → get, list, patch, update
pods → get, list, watch
```
Minimal footprint — can trigger a rolling update by patching the image tag, nothing else.

**Get CI token for pipeline:**
```bash
kubectl get secret ci-deployer-token -n library \
  -o jsonpath='{.data.token}' | base64 -d
```

### Apply RBAC
```bash
kubectl apply -f manifests/rbac/app-roles.yaml
kubectl apply -f manifests/rbac/ci-deployer.yaml
# or:
bash scripts/setup-security.sh
```

---

## 2. Pod Security Standards

Kubernetes [Pod Security Admission](https://kubernetes.io/docs/concepts/security/pod-security-admission/)
is enforced on all three application namespaces.

### Namespace labels

| Label | Value | Effect |
|---|---|---|
| `pod-security.kubernetes.io/enforce` | `baseline` | **Blocks** pods that violate baseline (privileged, hostPID, hostNetwork, dangerous capabilities) |
| `pod-security.kubernetes.io/warn` | `restricted` | **Warns** on restricted violations (user/group/seccomp) without blocking |
| `pod-security.kubernetes.io/audit` | `restricted` | **Logs** restricted violations in the audit log |

`baseline` enforcement is chosen because Nginx (frontend) needs to run as UID 101,
Moodle as UID 33 (www-data), and MariaDB/Postgres as UID 999 — all non-root, all
compliant with `baseline`. The `restricted` warn/audit layer surfaces any drift
toward less-secure specs without breaking deployments.

### securityContext applied to all containers

Every Helm-managed container now has:

```yaml
# Pod-level (spec.securityContext)
securityContext:
  runAsNonRoot: true
  runAsUser: <uid>    # 101=nginx, 33=www-data, 999=postgres/mariadb
  runAsGroup: <gid>
  fsGroup: <gid>      # databases only – ensures PVC ownership

# Container-level (spec.containers[].securityContext)
securityContext:
  allowPrivilegeEscalation: false
  capabilities:
    drop: [ALL]
  seccompProfile:
    type: RuntimeDefault

# Pod-level – prevents API server token auto-mount
automountServiceAccountToken: false
```

### Container UID map

| Component | Image User | UID |
|---|---|---|
| library-frontend | nginx | 101 |
| library-backend | appuser | — (set in Dockerfile) |
| library-db | postgres | 999 |
| student-portal-frontend | nginx | 101 |
| student-portal-backend | appuser | — (set in Dockerfile) |
| student-portal-db | postgres | 999 |
| moodle-app | www-data | 33 |
| moodle-db | mysql | 999 |

---

## 3. Image Vulnerability Scanning

All images are scanned with [Trivy](https://aquasecurity.github.io/trivy/) before
pushing to Docker Hub. The scan fails the pipeline on any HIGH or CRITICAL CVE.

### Install Trivy
```bash
curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh \
  | sh -s -- -b /usr/local/bin
```

### Scan all images
```bash
bash scripts/scan-images.sh
```

### Scan only fixable vulnerabilities
```bash
bash scripts/scan-images.sh --fix-only
```

### Scan a single image manually
```bash
trivy image --severity HIGH,CRITICAL abataoui/library-backend:latest
```

### What gets scanned
- OS packages (Alpine/Debian)
- Python packages (`pip` dependencies in `requirements.txt`)
- Node.js packages (`package.json` dependencies)

### Remediation workflow

1. Run `bash scripts/scan-images.sh` → find vulnerable packages
2. Update the relevant `requirements.txt` or `package.json` with a patched version
3. Rebuild the image: `docker build -f dockerfiles/<app>/Dockerfile -t abataoui/<app>:latest src/<app>/`
4. Re-scan to confirm the vulnerability is gone
5. Push the clean image: `docker push abataoui/<app>:latest`

### Reports
JSON reports are saved to `trivy-reports/` (gitignored). Run with `jq` installed for
an inline summary table; full JSON has CVSS scores, CWE IDs, and fix references.

---

## File Index

| File | Purpose |
|---|---|
| `manifests/rbac/app-roles.yaml` | app-operator + app-viewer Roles and RoleBindings (all 3 ns) |
| `manifests/rbac/ci-deployer.yaml` | CI/CD ServiceAccount, token, Role (all 3 ns) |
| `manifests/library/namespace.yaml` | PSS labels (enforce:baseline, warn/audit:restricted) |
| `manifests/student-portal/namespace.yaml` | PSS labels |
| `manifests/moodle/namespace.yaml` | PSS labels |
| `helm-charts/*/templates/frontend.yaml` | securityContext: nginx UID 101, drop ALL caps |
| `helm-charts/*/templates/backend.yaml` | securityContext: runAsNonRoot, drop ALL caps |
| `helm-charts/*/templates/postgres.yaml` | securityContext: UID 999, drop ALL caps |
| `helm-charts/moodle/templates/app.yaml` | securityContext: www-data UID 33, drop ALL caps |
| `helm-charts/moodle/templates/mariadb.yaml` | securityContext: UID 999, drop ALL caps |
| `scripts/scan-images.sh` | Trivy vulnerability scanner for all images |
| `scripts/setup-security.sh` | One-command: apply PSS labels + RBAC |

## Deploy

```bash
# Apply all security controls
bash scripts/setup-security.sh

# Verify
kubectl get namespaces library student-portal moodle \
  -o custom-columns='NS:.metadata.name,ENFORCE:.metadata.labels.pod-security\.kubernetes\.io/enforce'

kubectl get roles -n library
kubectl get roles -n student-portal
kubectl get roles -n moodle

# Scan images for vulnerabilities
bash scripts/scan-images.sh
```
