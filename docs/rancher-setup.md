# Rancher Setup Guide – University Kubernetes Platform

## Overview

Rancher is the cluster management UI for the university platform. It provides:

- Visual dashboard for all workloads, pods, and services
- Project and namespace organization
- Role-based user access control
- Resource monitoring (CPU, memory, network)
- Health monitoring and alerts

Rancher runs **inside** the `university-cluster` as a Helm release in the
`cattle-system` namespace and is exposed at `https://rancher.university.local`.

---

## Architecture

```
Browser
  │
  ▼
https://rancher.university.local
  │
  ▼
Nginx Ingress Controller (ingress-nginx namespace)
  │
  ▼
Rancher Service (cattle-system namespace)
  │
  ├── cert-manager (cattle-system / cert-manager namespace)
  └── Manages → university-cluster
                  ├── Project: University Apps
                  │     ├── student-portal
                  │     ├── moodle
                  │     └── library
                  └── Project: Infrastructure
                        ├── monitoring
                        └── ingress-nginx
```

---

## Prerequisites

- `university-cluster` is running and validated (`scripts/cluster-validate.sh` passes)
- `minikube tunnel -p university-cluster` is running in a separate terminal
- `helm` is installed (the setup script installs it if missing)

---

## 1. Install Rancher

Run the installation script:

```bash
chmod +x scripts/rancher-setup.sh
./scripts/rancher-setup.sh
```

The script performs:

| Step | Action |
|------|--------|
| 1 | Installs Helm if not present |
| 2 | Adds Jetstack repo and installs cert-manager v1.14.4 |
| 3 | Adds Rancher repo and installs Rancher (1 replica) |
| 4 | Adds `rancher.university.local` to `/etc/hosts` |
| 5 | Verifies the Rancher Ingress resource is created |

Expected runtime: **5–10 minutes** on first run.

---

## 2. First Login

1. Open your browser and go to: `https://rancher.university.local`
2. Accept the self-signed certificate warning.
3. Enter the bootstrap password: `University@2025`
4. You will be prompted to set a new permanent admin password.
5. Accept the Rancher Server URL (leave it as `rancher.university.local`).

---

## 3. Configure Projects and Namespaces

Projects in Rancher group namespaces for easier management and access control.

### Create Projects via UI

After logging in:

1. Navigate to **Cluster → Projects/Namespaces**
2. Click **Create Project**

| Project Name     | Namespaces to assign                          |
|------------------|-----------------------------------------------|
| University Apps  | `student-portal`, `moodle`, `library`         |
| Infrastructure   | `monitoring`, `ingress-nginx`, `cattle-system`|

### Via kubectl (equivalent)

Rancher projects are stored as Namespace annotations. The namespaces were
already created by `cluster-setup.sh`. Rancher auto-discovers them when you
assign them to a project in the UI.

---

## 4. Share Cluster Access (kubectl)

The access-sharing script creates a Kubernetes ServiceAccount and a kubeconfig
file for each team member so they can use `kubectl` directly:

```bash
chmod +x scripts/rancher-share-access.sh
./scripts/rancher-share-access.sh
```

This creates:

| File                              | Member  | Role          |
|-----------------------------------|---------|---------------|
| `kubeconfigs/member-abdo.kubeconfig`    | abdo    | cluster-admin |
| `kubeconfigs/member-ridha.kubeconfig`   | ridha   | cluster-admin |
| `kubeconfigs/member-member3.kubeconfig` | member3 | view (read-only) |

> **Security:** The `kubeconfigs/` directory is in `.gitignore`. Never commit
> these files. Distribute them to teammates through a secure channel
> (encrypted message, shared password manager, etc.).

### How team members use their kubeconfig

```bash
# Option 1 – use for one command
kubectl --kubeconfig=/path/to/member-ridha.kubeconfig get nodes

# Option 2 – set for the current terminal session
export KUBECONFIG=/path/to/member-ridha.kubeconfig
kubectl get nodes
kubectl get pods -A

# Option 3 – merge into existing kubeconfig
KUBECONFIG=~/.kube/config:/path/to/member-ridha.kubeconfig \
  kubectl config view --flatten > ~/.kube/config
```

---

## 5. Share Rancher UI Access

For team members to log into the Rancher dashboard:

1. Log into Rancher as admin.
2. Go to **☰ → Users & Authentication → Users**.
3. Click **Create User**.
4. Fill in username, display name, and password.
5. Assign the role:
   - `Administrator` for cluster-admin members
   - `Standard User` for read-only members
6. Share the credentials securely.

Each member opens `https://rancher.university.local` and logs in with their
own credentials.

---

## 6. RBAC Manifest

The file `manifests/rancher-rbac.yaml` contains the ServiceAccounts,
token secrets, and ClusterRoleBindings for all team members.
It is applied automatically by the share-access script, but can also be
applied manually:

```bash
kubectl apply -f manifests/rancher-rbac.yaml
```

---

## Verification Checklist

Run through this checklist to confirm the task is complete:

- [ ] `https://rancher.university.local` opens in the browser
- [ ] Admin login works with the new password
- [ ] Projects "University Apps" and "Infrastructure" are created
- [ ] All namespaces are assigned to the correct project
- [ ] Each team member can run `kubectl get nodes` with their kubeconfig
- [ ] Each team member can log into Rancher with their own account
- [ ] `scripts/cluster-validate.sh` still passes after Rancher installation

---

## Useful Commands

```bash
# Check Rancher pod status
kubectl get pods -n cattle-system

# Check cert-manager pod status
kubectl get pods -n cert-manager

# Get the Rancher ingress
kubectl get ingress -n cattle-system

# Restart Rancher if needed
kubectl rollout restart deployment/rancher -n cattle-system

# Upgrade Rancher to a newer version
helm upgrade rancher rancher-latest/rancher \
  --namespace cattle-system \
  --reuse-values

# Uninstall Rancher
helm uninstall rancher -n cattle-system
helm uninstall cert-manager -n cert-manager
```
