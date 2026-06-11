#!/usr/bin/env bash
# Validates that the university-cluster is stable and all required components
# are present. Exits with code 0 on full pass, 1 if any check fails.

set -euo pipefail

CLUSTER_NAME="university-cluster"
NAMESPACES=("student-portal" "moodle" "library" "monitoring")
REQUIRED_ADDONS=("ingress" "metrics-server" "storage-provisioner")

PASS=0; FAIL=0

# ── Colours ───────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; NC='\033[0m'
ok()   { echo -e "  ${GREEN}✔${NC}  $*"; ((PASS++)); }
fail() { echo -e "  ${RED}✖${NC}  $*"; ((FAIL++)); }
warn() { echo -e "  ${YELLOW}!${NC}  $*"; }
section() { echo -e "\n${CYAN}── $* ──${NC}"; }

# ── Checks ────────────────────────────────────────────────────────────────────
check_tools() {
  section "Required tools"
  for tool in kubectl minikube docker; do
    if command -v "$tool" &>/dev/null; then
      ok "$tool is installed"
    else
      fail "$tool is NOT installed"
    fi
  done
}

check_cluster_running() {
  section "Cluster status"
  STATUS=$(minikube status -p "$CLUSTER_NAME" --format='{{.Host}}' 2>/dev/null || echo "NotFound")
  if [ "$STATUS" = "Running" ]; then
    ok "Cluster '${CLUSTER_NAME}' is Running"
  else
    fail "Cluster '${CLUSTER_NAME}' status: ${STATUS}"
  fi
}

check_nodes() {
  section "Node readiness"
  TOTAL=$(kubectl get nodes --no-headers 2>/dev/null | wc -l)
  READY=$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready")

  if [ "$TOTAL" -ge 3 ]; then
    ok "Node count: ${TOTAL} (expected ≥ 3)"
  else
    fail "Node count: ${TOTAL} (expected ≥ 3)"
  fi

  if [ "$READY" -eq "$TOTAL" ]; then
    ok "All ${READY}/${TOTAL} nodes are Ready"
  else
    fail "Only ${READY}/${TOTAL} nodes are Ready"
  fi

  # Check control-plane node exists
  if kubectl get nodes --no-headers 2>/dev/null | grep -q "control-plane"; then
    ok "Control-plane node present"
  else
    fail "No control-plane node found"
  fi

  # Check worker labels
  WORKERS=$(kubectl get nodes --no-headers 2>/dev/null | grep -v "control-plane" | wc -l)
  if [ "$WORKERS" -ge 2 ]; then
    ok "Worker nodes: ${WORKERS} (expected ≥ 2)"
  else
    fail "Worker nodes: ${WORKERS} (expected ≥ 2)"
  fi
}

check_system_pods() {
  section "System pod health"
  NS="kube-system"
  NOT_RUNNING=$(kubectl get pods -n "$NS" --no-headers 2>/dev/null \
    | grep -v -E "Running|Completed" | wc -l)
  if [ "$NOT_RUNNING" -eq 0 ]; then
    ok "All kube-system pods are Running/Completed"
  else
    fail "${NOT_RUNNING} pod(s) in kube-system are not Running"
    kubectl get pods -n "$NS" --no-headers | grep -v -E "Running|Completed" || true
  fi
}

check_ingress() {
  section "Ingress controller"
  INGRESS_PODS=$(kubectl get pods -n ingress-nginx --no-headers 2>/dev/null \
    | grep -c "Running" || echo 0)
  if [ "$INGRESS_PODS" -ge 1 ]; then
    ok "Nginx Ingress controller is running (${INGRESS_PODS} pod(s))"
  else
    fail "Nginx Ingress controller is not running"
  fi
}

check_metrics_server() {
  section "Metrics server"
  METRICS_PODS=$(kubectl get pods -n kube-system -l k8s-app=metrics-server \
    --no-headers 2>/dev/null | grep -c "Running" || echo 0)
  if [ "$METRICS_PODS" -ge 1 ]; then
    ok "Metrics server is running"
  else
    fail "Metrics server is not running"
  fi
}

check_namespaces() {
  section "Application namespaces"
  for ns in "${NAMESPACES[@]}"; do
    if kubectl get namespace "$ns" &>/dev/null; then
      ok "Namespace '${ns}' exists"
    else
      fail "Namespace '${ns}' is missing"
    fi
  done
}

check_storage_class() {
  section "Storage class"
  DEFAULT_SC=$(kubectl get storageclass --no-headers 2>/dev/null \
    | grep "(default)" | awk '{print $1}')
  if [ -n "$DEFAULT_SC" ]; then
    ok "Default StorageClass: ${DEFAULT_SC}"
  else
    fail "No default StorageClass found"
  fi
}

check_dns() {
  section "CoreDNS"
  DNS_PODS=$(kubectl get pods -n kube-system -l k8s-app=kube-dns \
    --no-headers 2>/dev/null | grep -c "Running" || echo 0)
  if [ "$DNS_PODS" -ge 1 ]; then
    ok "CoreDNS is running (${DNS_PODS} pod(s))"
  else
    fail "CoreDNS is not running"
  fi
}

print_node_table() {
  section "Node summary"
  kubectl get nodes -o wide 2>/dev/null || true
}

print_result() {
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  if [ "$FAIL" -eq 0 ]; then
    echo -e "${GREEN}  RESULT: ALL CHECKS PASSED (${PASS}/${PASS})${NC}"
    echo "  Cluster is stable and ready for application deployment."
  else
    echo -e "${RED}  RESULT: ${FAIL} CHECK(S) FAILED  |  ${PASS} passed${NC}"
    echo "  Fix the failing checks before proceeding."
  fi
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
}

# ── Main ──────────────────────────────────────────────────────────────────────
echo -e "${CYAN}=== University Cluster Validation ===${NC}"
echo "  Profile: ${CLUSTER_NAME}"
echo "  Date   : $(date)"

check_tools
check_cluster_running
check_nodes
check_system_pods
check_dns
check_ingress
check_metrics_server
check_namespaces
check_storage_class
print_node_table
print_result

[ "$FAIL" -eq 0 ]
