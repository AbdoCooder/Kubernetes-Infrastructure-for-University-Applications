#!/usr/bin/env bash
# M4 setup: Ingress controller, cert-manager (TLS), restrictive NetworkPolicies.
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
die()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ── 1. Verify prerequisites ────────────────────────────────────────────────────
info "Checking prerequisites..."
command -v kubectl  >/dev/null 2>&1 || die "kubectl not found"
command -v helm     >/dev/null 2>&1 || die "helm not found"
kubectl cluster-info >/dev/null 2>&1 || die "No cluster reachable – run scripts/cluster-setup.sh first"

# ── 2. Enable Minikube Ingress addon (idempotent) ─────────────────────────────
info "Enabling Nginx Ingress Controller addon..."
if minikube addons list 2>/dev/null | grep -q "ingress.*enabled"; then
  warn "Ingress addon already enabled – skipping"
else
  minikube addons enable ingress
  info "Waiting for ingress-nginx pods to be ready..."
  kubectl wait --namespace ingress-nginx \
    --for=condition=ready pod \
    --selector=app.kubernetes.io/component=controller \
    --timeout=120s
fi

# Label the ingress-nginx namespace so NetworkPolicies can match it
kubectl label namespace ingress-nginx \
  kubernetes.io/metadata.name=ingress-nginx --overwrite

# ── 3. Install cert-manager ────────────────────────────────────────────────────
CERT_MGR_VERSION="v1.15.3"
info "Installing cert-manager ${CERT_MGR_VERSION}..."
helm repo add jetstack https://charts.jetstack.io --force-update

if helm status cert-manager -n cert-manager >/dev/null 2>&1; then
  warn "cert-manager already installed – upgrading..."
  helm upgrade cert-manager jetstack/cert-manager \
    --namespace cert-manager \
    --version "${CERT_MGR_VERSION}" \
    --set crds.enabled=true \
    --wait
else
  kubectl get namespace cert-manager >/dev/null 2>&1 || kubectl create namespace cert-manager
  helm install cert-manager jetstack/cert-manager \
    --namespace cert-manager \
    --version "${CERT_MGR_VERSION}" \
    --set crds.enabled=true \
    --wait
fi

info "Waiting for cert-manager webhooks to be ready..."
kubectl wait --namespace cert-manager \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/instance=cert-manager \
  --timeout=120s

# ── 4. Apply ClusterIssuers ────────────────────────────────────────────────────
info "Applying self-signed CA ClusterIssuers..."
kubectl apply -f manifests/cert-manager/cluster-issuer.yaml

info "Waiting for university-ca Certificate to be ready..."
kubectl wait --namespace cert-manager \
  --for=condition=ready certificate/university-ca \
  --timeout=60s

# ── 5. Apply TLS Certificates per namespace ────────────────────────────────────
info "Applying TLS Certificates for each application..."
kubectl apply -f manifests/cert-manager/certificates.yaml

# ── 6. Apply Ingress resources ─────────────────────────────────────────────────
info "Applying Ingress resources..."
kubectl apply -f manifests/ingress/library-ingress.yaml
kubectl apply -f manifests/ingress/student-portal-ingress.yaml
kubectl apply -f manifests/ingress/moodle-ingress.yaml

# ── 7. Apply restrictive NetworkPolicies ──────────────────────────────────────
info "Applying restrictive NetworkPolicies (deny-all + egress rules)..."
kubectl apply -f manifests/library/network-policy.yaml
kubectl apply -f manifests/student-portal/network-policy.yaml
kubectl apply -f manifests/moodle/network-policy.yaml

# ── 8. Add /etc/hosts entries ─────────────────────────────────────────────────
MINIKUBE_IP=$(minikube ip 2>/dev/null || echo "")
if [[ -n "${MINIKUBE_IP}" ]]; then
  info "Minikube IP: ${MINIKUBE_IP}"
  info "Adding /etc/hosts entries (requires sudo)..."
  for HOST in library.university.local portal.university.local moodle.university.local; do
    if grep -q "${HOST}" /etc/hosts; then
      warn "${HOST} already in /etc/hosts – skipping"
    else
      echo "${MINIKUBE_IP}  ${HOST}" | sudo tee -a /etc/hosts >/dev/null
      info "Added: ${MINIKUBE_IP}  ${HOST}"
    fi
  done
else
  warn "Could not determine Minikube IP. Add these manually to /etc/hosts:"
  echo "  <MINIKUBE_IP>  library.university.local"
  echo "  <MINIKUBE_IP>  portal.university.local"
  echo "  <MINIKUBE_IP>  moodle.university.local"
fi

# ── 9. Summary ────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  M4 Setup Complete${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo ""
echo "  Applications available at:"
echo "    https://library.university.local"
echo "    https://portal.university.local"
echo "    https://moodle.university.local"
echo ""
echo "  TLS: self-signed CA (university-ca-issuer)"
echo "  Note: Accept the browser security warning, or import the CA:"
echo "    kubectl get secret university-ca-secret -n cert-manager \\"
echo "      -o jsonpath='{.data.tls\.crt}' | base64 -d > university-ca.crt"
echo ""
echo "  Verify certificates:"
echo "    kubectl get certificates -A"
echo "  Verify Ingresses:"
echo "    kubectl get ingress -A"
echo "  Verify NetworkPolicies:"
echo "    kubectl get networkpolicies -A"
echo ""
