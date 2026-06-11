#!/usr/bin/env bash
# Creates a Docker registry pull secret (named 'regcred') in every app namespace.
# Required when images are pulled from a private registry (Docker Hub private repos,
# GitHub Container Registry, etc.).
# NOT needed for local Minikube builds (imagePullPolicy: IfNotPresent).
#
# Usage:
#   REGISTRY_USER=<user> REGISTRY_PASSWORD=<token> ./scripts/setup-registry-secret.sh
#
# Optional overrides:
#   REGISTRY_SERVER  – default: https://index.docker.io/v1/
#   REGISTRY_EMAIL   – default: team@university.local

set -euo pipefail

REGISTRY_SERVER="${REGISTRY_SERVER:-https://index.docker.io/v1/}"
REGISTRY_USER="${REGISTRY_USER:-}"
REGISTRY_PASSWORD="${REGISTRY_PASSWORD:-}"
REGISTRY_EMAIL="${REGISTRY_EMAIL:-team@university.local}"
SECRET_NAME="regcred"

NAMESPACES=("student-portal" "moodle" "library")

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'
BOLD='\033[1m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

# ── Validate inputs ───────────────────────────────────────────────────────────
[ -z "$REGISTRY_USER" ]     && error "REGISTRY_USER is not set. Export it before running."
[ -z "$REGISTRY_PASSWORD" ] && error "REGISTRY_PASSWORD is not set. Export it before running."

kubectl cluster-info &>/dev/null || error "Cannot reach cluster."

echo -e "${CYAN}${BOLD}=== Registry Secret Setup ===${NC}"
echo -e "  Server   : ${REGISTRY_SERVER}"
echo -e "  User     : ${REGISTRY_USER}"
echo -e "  Secret   : ${SECRET_NAME}"
echo ""

# ── Create secret in each namespace ──────────────────────────────────────────
for NS in "${NAMESPACES[@]}"; do
  echo -e "  Namespace: ${BOLD}${NS}${NC}"

  if kubectl get secret "$SECRET_NAME" -n "$NS" &>/dev/null; then
    warn "  Secret '${SECRET_NAME}' already exists in ${NS} — recreating."
    kubectl delete secret "$SECRET_NAME" -n "$NS"
  fi

  kubectl create secret docker-registry "$SECRET_NAME" \
    --namespace="$NS"                                   \
    --docker-server="$REGISTRY_SERVER"                  \
    --docker-username="$REGISTRY_USER"                  \
    --docker-password="$REGISTRY_PASSWORD"              \
    --docker-email="$REGISTRY_EMAIL"

  info "  Created secret '${SECRET_NAME}' in ${NS}."
  echo ""
done

# ── Patch deployments to use the secret ──────────────────────────────────────
echo -e "${CYAN}${BOLD}── Patching deployments ──${NC}"

PATCH='{"spec":{"template":{"spec":{"imagePullSecrets":[{"name":"regcred"}]}}}}'

DEPLOYMENTS=(
  "student-portal:student-portal-frontend"
  "student-portal:student-portal-backend"
  "moodle:moodle-app"
  "library:library-frontend"
  "library:library-backend"
)

for ENTRY in "${DEPLOYMENTS[@]}"; do
  NS="${ENTRY%%:*}"
  DEPLOY="${ENTRY##*:}"
  if kubectl get deployment "$DEPLOY" -n "$NS" &>/dev/null; then
    kubectl patch deployment "$DEPLOY" -n "$NS" --patch "$PATCH"
    info "  Patched ${NS}/${DEPLOY} with imagePullSecrets."
  else
    warn "  Deployment ${NS}/${DEPLOY} not found — skipping patch."
  fi
done

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
info "Registry secret '${SECRET_NAME}' is configured in all namespaces."
echo ""
echo "  Verify with:"
echo "    kubectl get secret regcred -n student-portal -o jsonpath='{.type}'"
echo ""
echo "  To remove the secret and revert to local builds:"
echo "    for ns in student-portal moodle library; do"
echo "      kubectl delete secret regcred -n \$ns"
echo "    done"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
