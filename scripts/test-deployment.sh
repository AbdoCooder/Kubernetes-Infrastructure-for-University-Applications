#!/usr/bin/env bash
# Each team member runs this script once to prove they can deploy to the cluster.
# It deploys a named test pod, verifies readiness, checks logs, then writes a
# result entry to docs/deployment-readiness.md automatically.
#
# Usage:
#   ./scripts/test-deployment.sh <your-name>
#
# Examples:
#   ./scripts/test-deployment.sh abdo
#   ./scripts/test-deployment.sh ridha
#   ./scripts/test-deployment.sh member3

set -euo pipefail

MEMBER="${1:-}"
NAMESPACE="team-test"
MANIFEST="manifests/test-pod.yaml"
READINESS_DOC="docs/deployment-readiness.md"
RESULT_FILE="/tmp/test-deploy-${MEMBER}-result.txt"

# ── Colours ───────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'
BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; }
section() { echo -e "\n${CYAN}${BOLD}── $* ──${NC}"; }

# ── Validate input ────────────────────────────────────────────────────────────
if [ -z "$MEMBER" ]; then
  echo "Usage: $0 <your-name>"
  echo "       $0 abdo"
  exit 1
fi

MEMBER_LOWER=$(echo "$MEMBER" | tr '[:upper:]' '[:lower:]' | tr -cs 'a-z0-9' '-' | sed 's/-$//')
DEPLOY_NAME="test-pod-${MEMBER_LOWER}"
SVC_NAME="test-svc-${MEMBER_LOWER}"
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

echo -e "${CYAN}${BOLD}=== Deployment Readiness Test ===${NC}"
echo -e "  Member   : ${BOLD}${MEMBER}${NC}"
echo -e "  Namespace: ${NAMESPACE}"
echo -e "  Time     : ${TIMESTAMP}"

# ── Check prerequisites ───────────────────────────────────────────────────────
section "Prerequisites"
PREREQ_PASS=true

for tool in kubectl; do
  if command -v "$tool" &>/dev/null; then
    info "$tool found: $(kubectl version --client --short 2>/dev/null | head -1 || echo 'ok')"
  else
    error "$tool is not installed. Run scripts/cluster-setup.sh first."
    PREREQ_PASS=false
  fi
done

if ! kubectl cluster-info &>/dev/null; then
  error "Cannot reach the cluster. Check your kubeconfig or start the cluster."
  PREREQ_PASS=false
fi

if [ "$PREREQ_PASS" = false ]; then
  exit 1
fi
info "Cluster is reachable."

# ── Create namespace ──────────────────────────────────────────────────────────
section "Namespace"
if kubectl get namespace "$NAMESPACE" &>/dev/null; then
  warn "Namespace '${NAMESPACE}' already exists."
else
  kubectl create namespace "$NAMESPACE"
  info "Created namespace: ${NAMESPACE}"
fi

# ── Apply manifests ───────────────────────────────────────────────────────────
section "Deploying test pod"

# Substitute member name into the template
TEMP_MANIFEST="/tmp/test-pod-${MEMBER_LOWER}.yaml"
sed "s/MEMBER_PLACEHOLDER/${MEMBER_LOWER}/g" "$MANIFEST" > "$TEMP_MANIFEST"

kubectl apply -f "$TEMP_MANIFEST" -n "$NAMESPACE"
info "Manifest applied for member: ${MEMBER_LOWER}"

# ── Wait for pod readiness ────────────────────────────────────────────────────
section "Waiting for pod readiness"
info "Waiting for deployment '${DEPLOY_NAME}' to be available (timeout: 2 min)..."

if kubectl rollout status deployment/"$DEPLOY_NAME" \
     -n "$NAMESPACE" --timeout=120s; then
  info "Deployment is ready."
  DEPLOY_STATUS="PASS"
else
  error "Deployment did not become ready within 2 minutes."
  DEPLOY_STATUS="FAIL"
fi

# ── Pod status ────────────────────────────────────────────────────────────────
section "Pod status"
POD_NAME=$(kubectl get pods -n "$NAMESPACE" \
  -l "app=test-pod,member=${MEMBER_LOWER}" \
  --no-headers -o custom-columns=':metadata.name' 2>/dev/null | head -1)

if [ -z "$POD_NAME" ]; then
  error "No pod found for member '${MEMBER_LOWER}'."
  POD_STATUS="NOT FOUND"
else
  POD_STATUS=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
    -o jsonpath='{.status.phase}' 2>/dev/null || echo "Unknown")
  READY_STATUS=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
    --no-headers -o custom-columns=':status.containerStatuses[0].ready' 2>/dev/null || echo "false")
  NODE=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
    -o jsonpath='{.spec.nodeName}' 2>/dev/null || echo "unknown")

  echo ""
  kubectl get pod "$POD_NAME" -n "$NAMESPACE" -o wide
  echo ""
  info "Pod phase  : ${POD_STATUS}"
  info "Container  : ready=${READY_STATUS}"
  info "Scheduled on node: ${NODE}"
fi

# ── Logs ──────────────────────────────────────────────────────────────────────
section "Pod logs"
LOG_STATUS="PASS"
if [ -n "$POD_NAME" ]; then
  LOGS=$(kubectl logs "$POD_NAME" -n "$NAMESPACE" --tail=20 2>/dev/null || echo "")
  if [ -n "$LOGS" ]; then
    info "Last 20 log lines from ${POD_NAME}:"
    echo "$LOGS"
  else
    warn "No logs yet (pod may be freshly started)."
  fi

  # Check for error signals in logs
  if echo "$LOGS" | grep -qiE 'error|fatal|panic|crash'; then
    warn "Errors detected in logs — see above."
    LOG_STATUS="WARN"
  else
    info "No errors in logs."
  fi
else
  LOG_STATUS="SKIP"
fi

# ── HTTP connectivity check ───────────────────────────────────────────────────
section "HTTP connectivity"
HTTP_STATUS="SKIP"
if [ -n "$POD_NAME" ] && [ "$POD_STATUS" = "Running" ]; then
  HTTP_RESPONSE=$(kubectl exec "$POD_NAME" -n "$NAMESPACE" -- \
    wget -qO- http://localhost/ 2>/dev/null | grep -o 'successful' || echo "")
  if [ "$HTTP_RESPONSE" = "successful" ]; then
    info "HTTP check passed — page content confirmed."
    HTTP_STATUS="PASS"
  else
    warn "HTTP check: unexpected response or empty body."
    HTTP_STATUS="WARN"
  fi
fi

# ── Overall result ────────────────────────────────────────────────────────────
section "Result"
OVERALL="PASS"
[ "$DEPLOY_STATUS" != "PASS" ] && OVERALL="FAIL"
[ "$POD_STATUS"    != "Running" ] && OVERALL="FAIL"

if [ "$OVERALL" = "PASS" ]; then
  echo -e "\n${GREEN}${BOLD}  ✔  DEPLOYMENT READINESS: PASS${NC}"
  echo -e "  ${MEMBER} can deploy to university-cluster.\n"
else
  echo -e "\n${RED}${BOLD}  ✖  DEPLOYMENT READINESS: FAIL${NC}"
  echo -e "  Check the errors above and record them in docs/deployment-readiness.md.\n"
fi

# ── Write result to temp file (used by verify-all-deployments.sh) ─────────────
cat > "$RESULT_FILE" <<EOF
MEMBER=${MEMBER}
TIMESTAMP=${TIMESTAMP}
DEPLOY_STATUS=${DEPLOY_STATUS}
POD_STATUS=${POD_STATUS}
LOG_STATUS=${LOG_STATUS}
HTTP_STATUS=${HTTP_STATUS}
OVERALL=${OVERALL}
NODE=${NODE:-unknown}
POD_NAME=${POD_NAME:-none}
EOF

info "Result saved to ${RESULT_FILE}"
echo ""
echo "  Next: run ./scripts/verify-all-deployments.sh to see the full team status."

# cleanup temp manifest
rm -f "$TEMP_MANIFEST"
