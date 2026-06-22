# How to Use — University Kubernetes Platform

A complete walkthrough from a fresh machine to a fully running cluster with all three
university applications, monitoring, security, and testing.

---

## Table of Contents

1. [Prerequisites](#1-prerequisites)
2. [Clone the Repository](#2-clone-the-repository)
3. [Provision the Cluster](#3-provision-the-cluster)
4. [Build the Application Images](#4-build-the-application-images)
5. [Deploy the Applications](#5-deploy-the-applications)
6. [Apply Advanced Features (M4)](#6-apply-advanced-features-m4)
7. [Access the Applications](#7-access-the-applications)
8. [Access the Monitoring Stack](#8-access-the-monitoring-stack)
9. [Run the Test Suites](#9-run-the-test-suites)
10. [Day-2 Operations](#10-day-2-operations)
11. [Tear Down](#11-tear-down)

---

## 1. Prerequisites

Install these tools before running anything else. The cluster-setup script will install
`kubectl` and `minikube` automatically, but it cannot install Docker.

| Tool | Min version | Install |
|------|-------------|---------|
| Docker | 20.x | https://docs.docker.com/get-docker/ |
| Git | any | `sudo apt install git` |
| curl | any | `sudo apt install curl` |

Make sure Docker is running before proceeding:

```bash
docker info
```

---

## 2. Clone the Repository

```bash
git clone https://github.com/AbdoCooder/Kubernetes-Infrastructure-for-University-Applications.git
cd Kubernetes-Infrastructure-for-University-Applications
```

---

## 3. Provision the Cluster

This script installs `kubectl` and `minikube` (if missing), then starts a **3-node cluster**
(1 control-plane + 2 workers) and enables the required addons.

```bash
bash scripts/cluster-setup.sh
```

What it does:
- Creates the `university-cluster` Minikube profile (3 nodes, 2 CPUs, 2 GB RAM each)
- Enables `ingress`, `metrics-server`, and `storage-provisioner` addons
- Creates namespaces: `student-portal`, `moodle`, `library`, `monitoring`

**Expected runtime:** 3–6 minutes on first run.

Verify the cluster is healthy:

```bash
bash scripts/cluster-validate.sh
```

Expected output: all 3 nodes `Ready`, all namespaces present, Ingress controller running.

---

## 4. Build the Application Images

The images can be built directly into Minikube's Docker daemon (no registry needed) or
pushed to Docker Hub.

### Option A — Build locally into Minikube (recommended for local runs)

```bash
bash scripts/build-push-images.sh local
```

Images are loaded straight into the cluster. No pull is needed.

### Option B — Push to Docker Hub

```bash
export REGISTRY=docker.io/<your-dockerhub-username>
bash scripts/build-push-images.sh registry
```

Then create the image pull secret so the cluster can pull them:

```bash
bash scripts/setup-registry-secret.sh
```

---

## 5. Deploy the Applications

Deploy all three apps (Library, Student Portal, Moodle) using Helm:

```bash
bash scripts/helm-deploy.sh
```

This runs `helm upgrade --install` for each chart. It is safe to run multiple times
(idempotent).

### Verify pods are running

```bash
kubectl get pods -n library
kubectl get pods -n student-portal
kubectl get pods -n moodle
```

All pods should reach `Running` status within 2–3 minutes.

### Quick endpoint check

```bash
bash scripts/validate-endpoints.sh
```

---

## 6. Apply Advanced Features (M4)

Run these four scripts in order to enable Ingress/TLS, security hardening, persistent
storage, and monitoring.

```bash
# 1. Ingress controller, cert-manager TLS, and NetworkPolicies
bash scripts/setup-m4.sh

# 2. RBAC roles, Pod Security Standards, CI service accounts
bash scripts/setup-security.sh

# 3. StorageClass, PVCs, and backup CronJobs
bash scripts/setup-storage.sh

# 4. Prometheus, Grafana, Alertmanager, Loki, Promtail
bash scripts/setup-monitoring.sh
```

### Add /etc/hosts entries for the Ingress hostnames

`setup-m4.sh` does this automatically (requires sudo). If it did not, run:

```bash
INGRESS_IP=$(minikube ip -p university-cluster)
echo "$INGRESS_IP  library.university.local portal.university.local moodle.university.local" \
  | sudo tee -a /etc/hosts
```

### Apply the Horizontal Pod Autoscalers

```bash
kubectl apply -f manifests/student-portal/hpa.yaml
kubectl apply -f manifests/library/hpa.yaml
kubectl apply -f manifests/moodle/hpa.yaml
```

---

## 7. Access the Applications

After M4 is applied, all three apps are reachable over HTTPS through the Ingress.

| Application | URL | Notes |
|-------------|-----|-------|
| Library | https://library.university.local | |
| Student Portal | https://portal.university.local | |
| Moodle LMS | https://moodle.university.local | admin / `<MOODLE_PASSWORD>` from secret |

> **Self-signed TLS:** The browser will show a certificate warning. This is expected —
> the CA is self-signed. Click "Advanced → Proceed" or import `university-ca.crt` as
> a trusted root CA to silence the warning.

### If the browser can't reach the URLs

The Ingress IP must be reachable. On Linux this usually works without a tunnel. On
macOS/Windows you need to run the following in a separate terminal:

```bash
minikube tunnel -p university-cluster
```

---

## 8. Access the Monitoring Stack

### Grafana (dashboards)

```bash
kubectl port-forward svc/kube-prometheus-stack-grafana 3000:80 -n monitoring
```

Open: http://localhost:3000  
Username: `admin`  
Password: `University@Grafana2025`

Pre-loaded dashboards: **University Applications Overview** and **University Database Health**.

### Prometheus (metrics + alert rules)

```bash
kubectl port-forward svc/kube-prometheus-stack-prometheus 9090:9090 -n monitoring
```

Open: http://localhost:9090

### Alertmanager

```bash
kubectl port-forward svc/kube-prometheus-stack-alertmanager 9093:9093 -n monitoring
```

Open: http://localhost:9093

### Loki (log queries via Grafana)

Loki is queried through Grafana's Explore panel. Select the **Loki** data source and
use a LogQL query such as:

```logql
{namespace="library"}
{namespace="student-portal"} |= "error"
```

---

## 9. Run the Test Suites

All test scripts write a machine-readable report file and exit `0` (all passed) or `1`
(one or more failures).

### Integration test — verifies all M4 features together

```bash
bash scripts/integration-test.sh
# Report: integration-test-report.txt
```

Run a single section:

```bash
bash scripts/integration-test.sh --section 17   # Ingress + TLS
bash scripts/integration-test.sh --section 18   # Security
bash scripts/integration-test.sh --section 19   # Storage
bash scripts/integration-test.sh --section 20   # Monitoring
bash scripts/integration-test.sh --section cross # Cross-component
```

### Chaos & resilience test — fault injection across all 7 scenarios

```bash
bash scripts/chaos-test.sh
# Report: chaos-test-report.txt
```

Run a single scenario:

```bash
bash scripts/chaos-test.sh --scenario pods     # pod self-healing
bash scripts/chaos-test.sh --scenario db       # database StatefulSet resilience
bash scripts/chaos-test.sh --scenario net      # network partition
bash scripts/chaos-test.sh --scenario rolling  # rolling update + rollback
bash scripts/chaos-test.sh --scenario stress   # resource exhaustion
bash scripts/chaos-test.sh --scenario alerts   # alert firing validation
bash scripts/chaos-test.sh --scenario cascade  # cascading failure
```

### Load test — k6 load generation + HPA scaling validation

```bash
bash scripts/load-test.sh
# Report: load-test-report.txt
```

This submits three k6 Jobs (one per app namespace) and monitors HPA replica counts
every 15 seconds throughout the test. Total runtime: ~5 minutes.

### Node failure & recovery test — simulates worker node crash and planned drain

```bash
bash scripts/node-failure-test.sh
# Report: node-failure-report.txt
```

Requires ≥ 2 worker nodes. If your cluster only has 1 worker:

```bash
minikube node add -p university-cluster
```

Run a single scenario:

```bash
bash scripts/node-failure-test.sh --scenario abrupt  # abrupt node failure
bash scripts/node-failure-test.sh --scenario drain   # graceful drain
```

### Full regression suite

```bash
bash scripts/integration-test.sh &&
bash scripts/chaos-test.sh       &&
bash scripts/load-test.sh        &&
bash scripts/node-failure-test.sh
```

---

## 10. Day-2 Operations

### Upgrade an application

```bash
# Upgrade all apps
bash scripts/helm-deploy.sh upgrade

# Upgrade one app
bash scripts/helm-deploy.sh upgrade library
```

### Roll back an application

```bash
bash scripts/helm-deploy.sh rollback student-portal
```

### Trigger an on-demand backup

```bash
bash scripts/backup-now.sh              # all 3 databases
bash scripts/backup-now.sh library      # library PostgreSQL only
bash scripts/backup-now.sh moodle       # Moodle MariaDB + data volume
```

### Restore a database from backup

```bash
# List available backups
bash scripts/restore-db.sh --app library --list

# Restore a specific dump
bash scripts/restore-db.sh --app library --file library-20260622-020000.sql.gz
```

### Scan images for vulnerabilities

```bash
bash scripts/scan-images.sh             # all images, HIGH + CRITICAL CVEs
bash scripts/scan-images.sh --fix-only  # only fixable vulnerabilities
```

### Watch HPA scaling in real time

```bash
kubectl get hpa -A -w
```

### Manual scale (bypass HPA temporarily)

```bash
kubectl scale deployment student-portal-backend -n student-portal --replicas=3
```

### View application logs

```bash
kubectl logs -n library -l app=library,app.kubernetes.io/component=backend -f
kubectl logs -n student-portal -l app=student-portal,app.kubernetes.io/component=backend -f
kubectl logs -n moodle -l app=moodle,app.kubernetes.io/component=app -f
```

---

## 11. Tear Down

### Stop the cluster (preserves state)

```bash
minikube stop -p university-cluster
```

Restart later with:

```bash
minikube start -p university-cluster
```

### Delete the cluster entirely

```bash
minikube delete -p university-cluster
```

This removes all data including PVCs. Take a backup first if you need the data.

---

## Quick Reference

| Goal | Command |
|------|---------|
| Start cluster | `minikube start -p university-cluster` |
| Stop cluster | `minikube stop -p university-cluster` |
| Deploy all apps | `bash scripts/helm-deploy.sh` |
| Check all pods | `kubectl get pods -A` |
| Check all HPAs | `kubectl get hpa -A` |
| Open Grafana | `kubectl port-forward svc/kube-prometheus-stack-grafana 3000:80 -n monitoring` |
| Run all tests | `bash scripts/integration-test.sh && bash scripts/chaos-test.sh` |
| Trigger backup | `bash scripts/backup-now.sh` |
| Restore DB | `bash scripts/restore-db.sh --app <name> --file <dump>` |
| Ingress tunnel (macOS/Windows) | `minikube tunnel -p university-cluster` |
