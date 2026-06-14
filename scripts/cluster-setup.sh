#!/usr/bin/env bash
# Provisions the university-cluster multi-node Minikube cluster.
# Installs kubectl and minikube if not already present, then starts
# a 3-node cluster (1 control-plane + 2 workers) with required addons.

set -euo pipefail

CLUSTER_NAME="university-cluster"
NODES=3
CPUS=2
MEMORY="2g"
DISK="20g"
K8S_VERSION="v1.30.0"

NAMESPACES=("student-portal" "moodle" "library" "monitoring")

# ── Colours ───────────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ── Dependency checks ─────────────────────────────────────────────────────────
check_docker() {
  if ! command -v docker &>/dev/null; then
    error "Docker is not installed. Install it from https://docs.docker.com/get-docker/"
  fi
  if ! docker info &>/dev/null; then
    error "Docker daemon is not running. Start it and retry."
  fi
  info "Docker: $(docker --version)"
}

install_kubectl() {
  if command -v kubectl &>/dev/null; then
    info "kubectl already installed: $(kubectl version --client --short 2>/dev/null || kubectl version --client)"
    return
  fi
  info "Installing kubectl..."
  ARCH=$(uname -m)
  case "$ARCH" in
    x86_64)  ARCH_KUBECTL="amd64" ;;
    aarch64) ARCH_KUBECTL="arm64" ;;
    *)       error "Unsupported architecture: $ARCH" ;;
  esac
  curl -fsSL "https://dl.k8s.io/release/$(curl -fsSL https://dl.k8s.io/release/stable.txt)/bin/linux/${ARCH_KUBECTL}/kubectl" \
    -o /tmp/kubectl
  chmod +x /tmp/kubectl
  sudo mv /tmp/kubectl /usr/local/bin/kubectl
  info "kubectl installed: $(kubectl version --client --short 2>/dev/null || kubectl version --client)"
}

install_minikube() {
  if command -v minikube &>/dev/null; then
    info "minikube already installed: $(minikube version --short)"
    return
  fi
  info "Installing minikube..."
  ARCH=$(uname -m)
  case "$ARCH" in
    x86_64)  ARCH_MK="amd64" ;;
    aarch64) ARCH_MK="arm64" ;;
    *)       error "Unsupported architecture: $ARCH" ;;
  esac
  curl -fsSL "https://storage.googleapis.com/minikube/releases/latest/minikube-linux-${ARCH_MK}" \
    -o /tmp/minikube
  chmod +x /tmp/minikube
  sudo mv /tmp/minikube /usr/local/bin/minikube
  info "minikube installed: $(minikube version --short)"
}

# ── Cluster lifecycle ─────────────────────────────────────────────────────────
cluster_exists() {
  minikube profile list 2>/dev/null | grep -q "^| ${CLUSTER_NAME}"
}

start_cluster() {
  if cluster_exists; then
    STATUS=$(minikube status -p "$CLUSTER_NAME" --format='{{.Host}}' 2>/dev/null || echo "Unknown")
    if [ "$STATUS" = "Running" ]; then
      warn "Cluster '${CLUSTER_NAME}' is already running. Skipping creation."
      return
    fi
    info "Cluster '${CLUSTER_NAME}' exists but is stopped. Starting it..."
    minikube start -p "$CLUSTER_NAME"
    return
  fi

  info "Creating cluster '${CLUSTER_NAME}' with ${NODES} nodes..."
  minikube start \
    --profile        "$CLUSTER_NAME" \
    --nodes          "$NODES" \
    --cpus           "$CPUS" \
    --memory         "$MEMORY" \
    --disk-size      "$DISK" \
    --driver         docker \
    --kubernetes-version "$K8S_VERSION" \
    --extra-config   apiserver.enable-admission-plugins=NamespaceLifecycle,LimitRanger,ServiceAccount,DefaultStorageClass,DefaultTolerationSeconds,MutatingAdmissionWebhook,ValidatingAdmissionWebhook,ResourceQuota
}

label_workers() {
  info "Labelling worker nodes..."
  # Control-plane node keeps its default taint; workers get role=worker label
  WORKERS=$(kubectl get nodes --no-headers \
    | grep -v "control-plane" \
    | awk '{print $1}')
  for node in $WORKERS; do
    kubectl label node "$node" node-role.kubernetes.io/worker=worker --overwrite
    info "  Labelled node: $node"
  done
}

enable_addons() {
  info "Enabling Minikube addons..."
  for addon in ingress metrics-server storage-provisioner; do
    minikube addons enable "$addon" -p "$CLUSTER_NAME"
    info "  Enabled: $addon"
  done
}

create_namespaces() {
  info "Creating application namespaces..."
  for ns in "${NAMESPACES[@]}"; do
    if kubectl get namespace "$ns" &>/dev/null; then
      warn "  Namespace '${ns}' already exists — skipped."
    else
      kubectl create namespace "$ns"
      info "  Created namespace: $ns"
    fi
  done
}

wait_for_nodes() {
  info "Waiting for all nodes to reach Ready state (timeout: 3 min)..."
  kubectl wait --for=condition=Ready nodes --all --timeout=180s
  info "All nodes are Ready."
}

wait_for_ingress() {
  info "Waiting for Ingress controller to be ready (timeout: 3 min)..."
  kubectl wait --namespace ingress-nginx \
    --for=condition=ready pod \
    --selector=app.kubernetes.io/component=controller \
    --timeout=180s
  info "Ingress controller is ready."
}

print_summary() {
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  info "Cluster '${CLUSTER_NAME}' is up and ready."
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""
  kubectl get nodes -o wide
  echo ""
  echo "Next steps:"
  echo "  Run the validator : ./scripts/cluster-validate.sh"
  echo "  Enable tunnel     : minikube tunnel -p ${CLUSTER_NAME}"
  echo "  Add to /etc/hosts :"
  echo "    127.0.0.1  student.university.local"
  echo "    127.0.0.1  moodle.university.local"
  echo "    127.0.0.1  library.university.local"
  echo ""
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
  info "=== University Cluster Setup ==="
  check_docker
  install_kubectl
  install_minikube
  start_cluster
  wait_for_nodes
  label_workers
  enable_addons
  create_namespaces
  wait_for_ingress
  print_summary
}

main "$@"
