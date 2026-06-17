#!/usr/bin/env bash
# Apply RBAC roles, Pod Security Standards, and CI ServiceAccounts.
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info() { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC}  $*"; }
die()  { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

kubectl cluster-info >/dev/null 2>&1 || die "No cluster reachable"

# ── 1. Pod Security Standards (namespace labels) ──────────────────────────────
info "Applying Pod Security Standards labels to namespaces..."
for NS in library student-portal moodle; do
  kubectl label namespace "${NS}" \
    pod-security.kubernetes.io/enforce=baseline \
    pod-security.kubernetes.io/warn=restricted \
    pod-security.kubernetes.io/audit=restricted \
    --overwrite
  info "  ${NS} → enforce:baseline  warn:restricted  audit:restricted"
done

# ── 2. RBAC roles ─────────────────────────────────────────────────────────────
info "Applying RBAC app-operator and app-viewer roles..."
kubectl apply -f manifests/rbac/app-roles.yaml

info "Applying CI/CD deployer ServiceAccounts and Roles..."
kubectl apply -f manifests/rbac/ci-deployer.yaml

# ── 3. Summary ────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Security Controls Applied${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo ""
echo "  Pod Security Standards:"
kubectl get namespaces library student-portal moodle \
  -o custom-columns='NAMESPACE:.metadata.name,ENFORCE:.metadata.labels.pod-security\.kubernetes\.io/enforce,WARN:.metadata.labels.pod-security\.kubernetes\.io/warn'
echo ""
echo "  RBAC Roles:"
kubectl get roles -A --field-selector metadata.name=app-operator -o wide 2>/dev/null || true
echo ""
echo "  CI Deployer ServiceAccounts:"
kubectl get serviceaccounts ci-deployer -n library -n student-portal -n moodle 2>/dev/null || true
echo ""
echo "  Image scanning:"
echo "    bash scripts/scan-images.sh"
echo ""
