#!/usr/bin/env bash
# Validates inter-pod networking, DNS resolution, image pull behaviour,
# and NetworkPolicy enforcement across all three application namespaces.
#
# Usage:
#   ./scripts/validate-networking.sh

set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'
PASS=0; FAIL=0; WARN=0

ok()      { echo -e "  ${GREEN}✔${NC}  $*"; ((PASS++)); }
fail()    { echo -e "  ${RED}✖${NC}  $*"; ((FAIL++)); }
warn()    { echo -e "  ${YELLOW}!${NC}  $*"; ((WARN++)); }
section() { echo -e "\n${CYAN}${BOLD}── $* ──${NC}"; }

check_cluster() {
  kubectl cluster-info &>/dev/null || { echo -e "${RED}Cannot reach cluster.${NC}"; exit 1; }
}

# ── Helper: get first Running pod in a namespace matching a label ─────────────
get_pod() {
  local NS="$1" LABEL="$2"
  kubectl get pods -n "$NS" -l "$LABEL" --no-headers \
    2>/dev/null | grep "Running" | awk '{print $1}' | head -1
}

# ── Helper: exec a command in a pod, return exit code ─────────────────────────
pod_exec() {
  local NS="$1" POD="$2"
  shift 2
  kubectl exec "$POD" -n "$NS" -- "$@" 2>/dev/null
}

# ── DNS resolution check ──────────────────────────────────────────────────────
check_dns() {
  local NS="$1" FROM_LABEL="$2" SERVICE="$3"
  local POD
  POD=$(get_pod "$NS" "$FROM_LABEL")
  [ -z "$POD" ] && { warn "No Running pod ($FROM_LABEL) in $NS to test DNS"; return; }

  if pod_exec "$NS" "$POD" nslookup "$SERVICE" &>/dev/null; then
    ok "DNS: ${NS}/${POD} resolves ${SERVICE}"
  elif pod_exec "$NS" "$POD" wget -qO- "http://${SERVICE}" &>/dev/null; then
    ok "DNS: ${NS}/${POD} resolves ${SERVICE} (via wget fallback)"
  else
    fail "DNS: ${NS}/${POD} cannot resolve ${SERVICE}"
  fi
}

# ── TCP connectivity check (nc -z host port) ──────────────────────────────────
check_tcp() {
  local NS="$1" FROM_LABEL="$2" TARGET_SVC="$3" PORT="$4"
  local POD
  POD=$(get_pod "$NS" "$FROM_LABEL")
  [ -z "$POD" ] && { warn "No Running pod ($FROM_LABEL) in $NS to test TCP to $TARGET_SVC:$PORT"; return; }

  if pod_exec "$NS" "$POD" sh -c "nc -z -w3 ${TARGET_SVC} ${PORT}" &>/dev/null; then
    ok "TCP: ${FROM_LABEL} → ${TARGET_SVC}:${PORT} open"
  else
    fail "TCP: ${FROM_LABEL} → ${TARGET_SVC}:${PORT} not reachable"
  fi
}

# ── Cross-namespace isolation check ──────────────────────────────────────────
# Verifies that a pod in one app NS cannot reach a DB in another app NS.
check_isolation() {
  local SRC_NS="$1" FROM_LABEL="$2" TARGET_SVC="$3" TARGET_PORT="$4"
  local POD
  POD=$(get_pod "$SRC_NS" "$FROM_LABEL")
  [ -z "$POD" ] && { warn "No Running pod to test cross-NS isolation from ${SRC_NS}"; return; }

  if pod_exec "$SRC_NS" "$POD" sh -c "nc -z -w2 ${TARGET_SVC}.${TARGET_SVC%%-*}.svc.cluster.local ${TARGET_PORT}" &>/dev/null; then
    fail "ISOLATION: ${SRC_NS} can reach ${TARGET_SVC}:${TARGET_PORT} (NetworkPolicy may not be enforced)"
  else
    ok "ISOLATION: ${SRC_NS} cannot reach ${TARGET_SVC}:${TARGET_PORT} (correctly blocked)"
  fi
}

# ── Image pull status check ───────────────────────────────────────────────────
check_image_pull() {
  local NS="$1" DEPLOY="$2"
  local PULL_ERRORS
  PULL_ERRORS=$(kubectl get events -n "$NS" \
    --field-selector reason=Failed \
    2>/dev/null | grep -c "ImagePullBackOff\|ErrImagePull\|image pull" || echo 0)

  local POD_STATUS
  POD_STATUS=$(kubectl get pods -n "$NS" -l "app=${NS}" --no-headers 2>/dev/null \
    | grep -c "ImagePullBackOff\|ErrImagePull" || echo 0)

  if [ "$PULL_ERRORS" -gt 0 ] || [ "$POD_STATUS" -gt 0 ]; then
    fail "Image pull errors in ${NS}/${DEPLOY} — check: kubectl describe pod -n ${NS}"
  else
    ok "Image pull: no errors in ${NS}/${DEPLOY}"
  fi
}

# ── NetworkPolicy existence check ─────────────────────────────────────────────
check_netpol() {
  local NS="$1"
  local COUNT
  COUNT=$(kubectl get networkpolicy -n "$NS" --no-headers 2>/dev/null | wc -l)
  if [ "$COUNT" -ge 1 ]; then
    ok "NetworkPolicy: ${COUNT} polic(ies) defined in ${NS}"
    kubectl get networkpolicy -n "$NS" --no-headers 2>/dev/null \
      | awk '{print "    - "$1}' || true
  else
    warn "NetworkPolicy: none defined in ${NS} — all traffic is allowed by default"
  fi
}

# ── ResourceQuota check ───────────────────────────────────────────────────────
check_quota() {
  local NS="$1"
  if kubectl get resourcequota -n "$NS" --no-headers 2>/dev/null | grep -q .; then
    ok "ResourceQuota: defined in ${NS}"
    kubectl get resourcequota -n "$NS" 2>/dev/null | sed 's/^/    /' || true
  else
    warn "ResourceQuota: not defined in ${NS}"
  fi
}

# ── Per-app networking tests ───────────────────────────────────────────────────
check_student_portal() {
  section "student-portal – networking"
  check_netpol    "student-portal"
  check_quota     "student-portal"
  check_dns       "student-portal" "component=frontend"  "student-portal-backend-svc"
  check_dns       "student-portal" "component=backend"   "student-portal-db-svc"
  check_tcp       "student-portal" "component=frontend"  "student-portal-backend-svc"  "8000"
  check_tcp       "student-portal" "component=backend"   "student-portal-db-svc"       "5432"
  check_image_pull "student-portal" "student-portal-frontend"
  check_image_pull "student-portal" "student-portal-backend"
}

check_moodle() {
  section "moodle – networking"
  check_netpol    "moodle"
  check_quota     "moodle"
  check_dns       "moodle" "component=app"  "moodle-db-svc"
  check_tcp       "moodle" "component=app"  "moodle-db-svc"  "3306"
  check_image_pull "moodle" "moodle-app"
}

check_library() {
  section "library – networking"
  check_netpol    "library"
  check_quota     "library"
  check_dns       "library" "component=frontend"  "library-backend-svc"
  check_dns       "library" "component=backend"   "library-db-svc"
  check_tcp       "library" "component=frontend"  "library-backend-svc"  "5000"
  check_tcp       "library" "component=backend"   "library-db-svc"       "5432"
  check_image_pull "library" "library-frontend"
  check_image_pull "library" "library-backend"
}

check_cross_namespace_isolation() {
  section "Cross-namespace isolation"
  # student-portal backend must NOT reach moodle's DB
  check_isolation "student-portal" "component=backend" "moodle-db-svc"           "3306"
  # library backend must NOT reach student-portal's DB
  check_isolation "library"        "component=backend" "student-portal-db-svc"   "5432"
  # moodle app must NOT reach library's DB
  check_isolation "moodle"         "component=app"     "library-db-svc"          "5432"
}

check_coredns() {
  section "CoreDNS"
  local DNS_PODS
  DNS_PODS=$(kubectl get pods -n kube-system -l k8s-app=kube-dns \
    --no-headers 2>/dev/null | grep -c "Running" || echo 0)
  if [ "$DNS_PODS" -ge 1 ]; then
    ok "CoreDNS: ${DNS_PODS} pod(s) Running"
  else
    fail "CoreDNS: no Running pods in kube-system"
  fi

  # Verify a pod can resolve cluster.local
  local PROBE_NS="student-portal"
  local PROBE_POD
  PROBE_POD=$(kubectl get pods -n "$PROBE_NS" --no-headers 2>/dev/null \
    | grep "Running" | awk '{print $1}' | head -1)
  if [ -n "$PROBE_POD" ]; then
    if pod_exec "$PROBE_NS" "$PROBE_POD" \
         nslookup kubernetes.default.svc.cluster.local &>/dev/null; then
      ok "CoreDNS: kubernetes.default.svc.cluster.local resolves correctly"
    else
      fail "CoreDNS: failed to resolve kubernetes.default.svc.cluster.local"
    fi
  fi
}

# ── Final report ──────────────────────────────────────────────────────────────
print_report() {
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  local TOTAL=$((PASS + FAIL + WARN))
  if [ "$FAIL" -eq 0 ]; then
    echo -e "${GREEN}${BOLD}  RESULT: ALL CHECKS PASSED  ✔  (${PASS}/${TOTAL})${NC}"
    echo "  Deployments pull images reliably and communicate correctly."
  else
    echo -e "${RED}${BOLD}  RESULT: ${FAIL} CHECK(S) FAILED${NC}"
    echo -e "  Passed: ${PASS}  |  Warnings: ${WARN}  |  Failed: ${FAIL}"
    echo ""
    echo "  Common fixes:"
    echo "    Image pull errors  → run scripts/setup-registry-secret.sh"
    echo "    DNS failures       → kubectl rollout restart -n kube-system deploy/coredns"
    echo "    TCP failures       → check NetworkPolicy and pod readiness"
    echo "    Cross-NS not blocked → apply manifests/*/network-policy.yaml"
  fi
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
}

# ── Main ──────────────────────────────────────────────────────────────────────
echo -e "${CYAN}${BOLD}=== Networking Validation ===${NC}"
echo -e "  Date: $(date '+%Y-%m-%d %H:%M:%S')"

check_cluster
check_coredns
check_student_portal
check_moodle
check_library
check_cross_namespace_isolation
print_report

[ "$FAIL" -eq 0 ]
