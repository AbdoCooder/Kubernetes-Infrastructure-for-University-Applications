# Local Setup Guide – University Kubernetes Platform

## Prerequisites

The setup script handles kubectl and minikube installation automatically.
You only need to have the following installed beforehand:

| Tool       | Minimum Version | Install                                   |
|------------|-----------------|-------------------------------------------|
| Docker     | 20.x+           | https://docs.docker.com/get-docker/       |
| Git        | any             | `sudo apt install git`                    |
| curl       | any             | `sudo apt install curl`                   |

> Docker must be running before you execute any script.

---

## 1. Clone the Repository

```bash
git clone https://github.com/AbdoCooder/Kubernetes-Infrastructure-for-University-Applications.git
cd Kubernetes-Infrastructure-for-University-Applications
```

---

## 2. Provision the Cluster

The setup script installs kubectl and minikube (if missing), then starts a
**3-node Minikube cluster** (1 control-plane + 2 workers) and enables all
required addons.

```bash
chmod +x scripts/cluster-setup.sh
./scripts/cluster-setup.sh
```

What it does, in order:

1. Checks Docker is running
2. Installs `kubectl` to `/usr/local/bin` if absent
3. Installs `minikube` to `/usr/local/bin` if absent
4. Creates the `university-cluster` profile with 3 nodes, 2 CPUs, 2 GB RAM each
5. Waits for all nodes to reach `Ready`
6. Labels the two worker nodes
7. Enables `ingress`, `metrics-server`, and `storage-provisioner` addons
8. Creates namespaces: `student-portal`, `moodle`, `library`, `monitoring`
9. Waits for the Nginx Ingress controller pod to be ready

Expected runtime: **3–6 minutes** on first run (image pulls included).

---

## 3. Validate the Cluster

After setup completes, run the validation script to confirm everything is healthy:

```bash
chmod +x scripts/cluster-validate.sh
./scripts/cluster-validate.sh
```

A passing run looks like:

```
── Required tools ──
  ✔  kubectl is installed
  ✔  minikube is installed
  ✔  docker is installed

── Cluster status ──
  ✔  Cluster 'university-cluster' is Running

── Node readiness ──
  ✔  Node count: 3 (expected ≥ 3)
  ✔  All 3/3 nodes are Ready
  ✔  Control-plane node present
  ✔  Worker nodes: 2 (expected ≥ 2)

── System pod health ──
  ✔  All kube-system pods are Running/Completed

── CoreDNS ──
  ✔  CoreDNS is running (2 pod(s))

── Ingress controller ──
  ✔  Nginx Ingress controller is running (1 pod(s))

── Metrics server ──
  ✔  Metrics server is running

── Application namespaces ──
  ✔  Namespace 'student-portal' exists
  ✔  Namespace 'moodle' exists
  ✔  Namespace 'library' exists
  ✔  Namespace 'monitoring' exists

── Storage class ──
  ✔  Default StorageClass: standard

  RESULT: ALL CHECKS PASSED (14/14)
  Cluster is stable and ready for application deployment.
```

---

## 4. Enable External Access

To reach the applications through a browser you need the Minikube tunnel
running in a separate terminal:

```bash
minikube tunnel -p university-cluster
```

Then add the following lines to `/etc/hosts` (requires sudo):

```
127.0.0.1   student.university.local
127.0.0.1   moodle.university.local
127.0.0.1   library.university.local
```

```bash
echo "127.0.0.1   student.university.local" | sudo tee -a /etc/hosts
echo "127.0.0.1   moodle.university.local"  | sudo tee -a /etc/hosts
echo "127.0.0.1   library.university.local" | sudo tee -a /etc/hosts
```

---

## 5. Common Commands

```bash
# Switch kubectl context to this cluster
kubectl config use-context university-cluster

# List all nodes
kubectl get nodes -o wide

# List all pods across all namespaces
kubectl get pods -A

# Check addon status
minikube addons list -p university-cluster

# Stop the cluster (preserves state)
minikube stop -p university-cluster

# Start the cluster again
minikube start -p university-cluster

# Delete the cluster entirely
minikube delete -p university-cluster
```

---

## Cluster Architecture

See [`docs/cluster-architecture.md`](./cluster-architecture.md) for the full
node layout, namespace map, networking diagram, and storage table.
