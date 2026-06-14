#!/usr/bin/env bash
# Creates a ServiceAccount + kubeconfig for each team member.
# Each member gets a kubeconfig file in ./kubeconfigs/ that they can use
# with kubectl directly — no Rancher UI login required for CLI access.
#
# Usage:
#   ./scripts/rancher-share-access.sh
#
# Output:
#   kubeconfigs/member-<name>.kubeconfig

set -euo pipefail

CLUSTER_NAME="university-cluster"
OUTPUT_DIR="kubeconfigs"

# ── Team members ──────────────────────────────────────────────────────────────
# Format: "name:role"
# Roles:  cluster-admin | view (read-only)
# Add or remove members here.
declare -a MEMBERS=(
  "abdo:cluster-admin"
  "ridha:cluster-admin"
  "member3:view"
)

# ── Colours ───────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ── Helpers ───────────────────────────────────────────────────────────────────
check_cluster() {
  kubectl cluster-info &>/dev/null || error "Cannot reach cluster. Is it running?"
}

create_member() {
  local NAME="$1"
  local ROLE="$2"
  local NAMESPACE="kube-system"
  local SA_NAME="team-${NAME}"

  info "Setting up member: ${NAME} (role: ${ROLE})"

  # ServiceAccount
  if kubectl get serviceaccount "$SA_NAME" -n "$NAMESPACE" &>/dev/null; then
    warn "  ServiceAccount '${SA_NAME}' already exists — skipping creation."
  else
    kubectl create serviceaccount "$SA_NAME" -n "$NAMESPACE"
    info "  Created ServiceAccount: ${SA_NAME}"
  fi

  # ClusterRoleBinding
  local BINDING_NAME="team-${NAME}-binding"
  if kubectl get clusterrolebinding "$BINDING_NAME" &>/dev/null; then
    warn "  ClusterRoleBinding '${BINDING_NAME}' already exists — skipping."
  else
    kubectl create clusterrolebinding "$BINDING_NAME" \
      --clusterrole="$ROLE"                           \
      --serviceaccount="${NAMESPACE}:${SA_NAME}"
    info "  Bound ClusterRole '${ROLE}' to ${SA_NAME}"
  fi

  # Token secret (works on k8s 1.24+ where tokens are not auto-created)
  local SECRET_NAME="team-${NAME}-token"
  if ! kubectl get secret "$SECRET_NAME" -n "$NAMESPACE" &>/dev/null; then
    kubectl apply -f - <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: ${SECRET_NAME}
  namespace: ${NAMESPACE}
  annotations:
    kubernetes.io/service-account.name: ${SA_NAME}
type: kubernetes.io/service-account-token
EOF
    info "  Created token Secret: ${SECRET_NAME}"
    # Wait for the token to be populated
    for i in $(seq 1 10); do
      TOKEN=$(kubectl get secret "$SECRET_NAME" -n "$NAMESPACE" \
        -o jsonpath='{.data.token}' 2>/dev/null | base64 -d 2>/dev/null || echo "")
      [ -n "$TOKEN" ] && break
      sleep 2
    done
  fi

  generate_kubeconfig "$NAME" "$SECRET_NAME" "$NAMESPACE"
}

generate_kubeconfig() {
  local NAME="$1"
  local SECRET_NAME="$2"
  local NAMESPACE="$3"
  local OUT_FILE="${OUTPUT_DIR}/member-${NAME}.kubeconfig"

  # Cluster info
  local SERVER
  SERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')

  local CA_DATA
  CA_DATA=$(kubectl get secret "$SECRET_NAME" -n "$NAMESPACE" \
    -o jsonpath='{.data.ca\.crt}' 2>/dev/null || \
    kubectl config view --raw --minify \
      -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')

  local TOKEN
  TOKEN=$(kubectl get secret "$SECRET_NAME" -n "$NAMESPACE" \
    -o jsonpath='{.data.token}' | base64 -d)

  mkdir -p "$OUTPUT_DIR"

  cat > "$OUT_FILE" <<EOF
apiVersion: v1
kind: Config
clusters:
- cluster:
    certificate-authority-data: ${CA_DATA}
    server: ${SERVER}
  name: ${CLUSTER_NAME}
contexts:
- context:
    cluster: ${CLUSTER_NAME}
    user: team-${NAME}
  name: ${CLUSTER_NAME}-${NAME}
current-context: ${CLUSTER_NAME}-${NAME}
users:
- name: team-${NAME}
  user:
    token: ${TOKEN}
EOF

  chmod 600 "$OUT_FILE"
  info "  Kubeconfig written: ${OUT_FILE}"
}

verify_access() {
  local NAME="$1"
  local OUT_FILE="${OUTPUT_DIR}/member-${NAME}.kubeconfig"
  info "  Verifying access for ${NAME}..."
  if KUBECONFIG="$OUT_FILE" kubectl get nodes --no-headers &>/dev/null; then
    info "  Access verified for ${NAME}."
  else
    warn "  Could not verify access for ${NAME} — check ${OUT_FILE}"
  fi
}

print_summary() {
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  info "Kubeconfigs generated in ./${OUTPUT_DIR}/"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo ""
  ls -1 "${OUTPUT_DIR}/"
  echo ""
  echo "  Share each file securely with the corresponding team member."
  echo "  Usage on their machine:"
  echo "    export KUBECONFIG=/path/to/member-<name>.kubeconfig"
  echo "    kubectl get nodes"
  echo ""
  warn "  NOTE: kubeconfigs/ is listed in .gitignore — never commit them."
  echo ""
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
  echo -e "${CYAN}=== Team Access Setup ===${NC}"
  check_cluster

  for entry in "${MEMBERS[@]}"; do
    NAME="${entry%%:*}"
    ROLE="${entry##*:}"
    create_member "$NAME" "$ROLE"
    verify_access "$NAME"
    echo ""
  done

  print_summary
}

main "$@"
