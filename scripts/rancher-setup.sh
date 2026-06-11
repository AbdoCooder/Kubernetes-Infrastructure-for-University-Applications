#!/usr/bin/env bash
# Installs cert-manager and Rancher on the university-cluster via Helm.
# Rancher is exposed at https://rancher.university.local through the Nginx Ingress.
# Run AFTER cluster-setup.sh has completed successfully.

set -euo pipefail

CLUSTER_NAME="university-cluster"
RANCHER_HOSTNAME="rancher.university.local"
RANCHER_NAMESPACE="cattle-system"
CERT_MANAGER_NAMESPACE="cert-manager"
CERT_MANAGER_VERSION="v1.14.4"
BOOTSTRAP_PASSWORD="University@2025"

# ── Colours ───────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ── Helpers ───────────────────────────────────────────────────────────────────
install_helm() {
  if command -v helm &>/dev/null; then
    info "Helm already installed: $(helm version --short)"
    return
  fi
  info "Installing Helm..."
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
  info "Helm installed: $(helm version --short)"
}

check_cluster() {
  if ! kubectl cluster-info &>/dev/null; then
    error "Cannot reach cluster. Run scripts/cluster-setup.sh first."
  fi
  STATUS=$(minikube status -p "$CLUSTER_NAME" --format='{{.Host}}' 2>/dev/null || echo "Unknown")
  if [ "$STATUS" != "Running" ]; then
    error "Cluster '${CLUSTER_NAME}' is not running (status: ${STATUS})."
  fi
  info "Cluster '${CLUSTER_NAME}' is reachable."
}

# ── cert-manager ──────────────────────────────────────────────────────────────
install_cert_manager() {
  if helm status cert-manager -n "$CERT_MANAGER_NAMESPACE" &>/dev/null; then
    warn "cert-manager already installed — skipping."
    return
  fi

  info "Adding Jetstack Helm repo..."
  helm repo add jetstack https://charts.jetstack.io --force-update
  helm repo update

  info "Installing cert-manager ${CERT_MANAGER_VERSION}..."
  helm install cert-manager jetstack/cert-manager \
    --namespace        "$CERT_MANAGER_NAMESPACE" \
    --create-namespace \
    --version          "$CERT_MANAGER_VERSION"   \
    --set crds.enabled=true                      \
    --wait --timeout 5m

  info "cert-manager is ready."
}

# ── Rancher ───────────────────────────────────────────────────────────────────
install_rancher() {
  if helm status rancher -n "$RANCHER_NAMESPACE" &>/dev/null; then
    warn "Rancher already installed — skipping."
    return
  fi

  info "Adding Rancher Helm repo..."
  helm repo add rancher-latest https://releases.rancher.com/server-charts/latest --force-update
  helm repo update

  info "Creating namespace '${RANCHER_NAMESPACE}'..."
  kubectl create namespace "$RANCHER_NAMESPACE" 2>/dev/null || true

  info "Installing Rancher (hostname: ${RANCHER_HOSTNAME})..."
  helm install rancher rancher-latest/rancher \
    --namespace "$RANCHER_NAMESPACE"               \
    --set hostname="$RANCHER_HOSTNAME"             \
    --set bootstrapPassword="$BOOTSTRAP_PASSWORD"  \
    --set replicas=1                               \
    --set ingress.tls.source=rancher               \
    --set global.cattle.psp.enabled=false          \
    --wait --timeout 10m

  info "Rancher installed successfully."
}

# ── /etc/hosts entry ──────────────────────────────────────────────────────────
add_hosts_entry() {
  if grep -q "$RANCHER_HOSTNAME" /etc/hosts 2>/dev/null; then
    warn "/etc/hosts already contains ${RANCHER_HOSTNAME} — skipping."
    return
  fi
  info "Adding ${RANCHER_HOSTNAME} to /etc/hosts..."
  echo "127.0.0.1   ${RANCHER_HOSTNAME}" | sudo tee -a /etc/hosts
}

# ── Rancher Ingress ───────────────────────────────────────────────────────────
# Rancher creates its own Ingress resource; we verify it exists.
verify_ingress() {
  info "Verifying Rancher Ingress..."
  for i in $(seq 1 12); do
    if kubectl get ingress -n "$RANCHER_NAMESPACE" 2>/dev/null | grep -q rancher; then
      info "Rancher Ingress is present."
      return
    fi
    warn "Waiting for Rancher Ingress... (${i}/12)"
    sleep 10
  done
  warn "Rancher Ingress not yet visible — check: kubectl get ingress -n ${RANCHER_NAMESPACE}"
}

print_summary() {
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  info "Rancher is up."
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""
  echo "  URL              : https://${RANCHER_HOSTNAME}"
  echo "  Bootstrap password: ${BOOTSTRAP_PASSWORD}"
  echo "  (You will be asked to change it on first login)"
  echo ""
  echo "  Make sure minikube tunnel is running in another terminal:"
  echo "    minikube tunnel -p ${CLUSTER_NAME}"
  echo ""
  echo "  Next step: run scripts/rancher-share-access.sh"
  echo "             to create team member kubeconfigs."
  echo ""
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
  echo -e "${CYAN}=== Rancher Setup ===${NC}"
  install_helm
  check_cluster
  install_cert_manager
  install_rancher
  add_hosts_entry
  verify_ingress
  print_summary
}

main "$@"
