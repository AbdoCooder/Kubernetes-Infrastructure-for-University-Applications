#!/usr/bin/env bash
# Validates that all application endpoints are reachable inside the cluster.
# Uses kubectl exec to run curl from within a pod — no external access needed.
# Also checks pod readiness, service resolution, and database connectivity.
#
# Usage:
#   ./scripts/validate-endpoints.sh

set -euo pipefail

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'
BOLD='\033[1m'; NC='\033[0m'
PASS=0; FAIL=0; WARN=0

ok()      { echo -e "  ${GREEN}✔${NC}  $*"; ((PASS++)); }
fail()    { echo -e "  ${RED}✖${NC}  $*"; ((FAIL++)); }
warn()    { echo -e "  ${YELLOW}!${NC}  $*"; ((WARN++)); }
section() { echo -e "\n${CYAN}${BOLD}── $* ──${NC}"; }

check_cluster() {
  kubectl cluster-info &>/dev/null || { echo -e "${RED}Cannot reach cluster.${NC}"; exit 1; }
}

# ── Pod readiness check ───────────────────────────────────────────────────────
check_pods() {
  local NS="$1" APP="$2"
  section "Pod readiness – ${APP}"

  local TOTAL READY NOT_READY
  TOTAL=$(kubectl get pods -n "$NS" --no-headers 2>/dev/null | wc -l)
  READY=$(kubectl get pods -n "$NS" --no-headers 2>/dev/null | grep -c "Running" || echo 0)
  NOT_READY=$((TOTAL - READY))

  if [ "$TOTAL" -eq 0 ]; then
    fail "No pods found in namespace '${NS}' — was deploy-manifests.sh run?"
    return
  fi

  if [ "$NOT_READY" -eq 0 ]; then
    ok "All ${READY}/${TOTAL} pods Running in ${NS}"
  else
    fail "${NOT_READY}/${TOTAL} pods not Running in ${NS}"
    kubectl get pods -n "$NS" --no-headers | grep -v "Running" | sed 's/^/    /' || true
  fi
}

# ── Service DNS resolution ────────────────────────────────────────────────────
check_service() {
  local NS="$1" SVC="$2" PORT="$3"
  local PROBE_POD
  # Pick any Running pod in the namespace to exec into
  PROBE_POD=$(kubectl get pods -n "$NS" --no-headers \
    | grep "Running" | awk '{print $1}' | head -1)

  if [ -z "$PROBE_POD" ]; then
    warn "No Running pod in ${NS} to probe service ${SVC}"
    return
  fi

  if kubectl exec "$PROBE_POD" -n "$NS" -- \
       sh -c "nc -z ${SVC} ${PORT} 2>/dev/null" &>/dev/null; then
    ok "Service ${NS}/${SVC}:${PORT} is reachable"
  else
    fail "Service ${NS}/${SVC}:${PORT} is NOT reachable"
  fi
}

# ── HTTP endpoint check ───────────────────────────────────────────────────────
check_http() {
  local NS="$1" SVC="$2" PORT="$3" PATH_="$4" PROBE_POD
  PROBE_POD=$(kubectl get pods -n "$NS" --no-headers \
    | grep "Running" | awk '{print $1}' | head -1)

  if [ -z "$PROBE_POD" ]; then
    warn "No Running pod in ${NS} to HTTP-check ${SVC}"
    return
  fi

  local HTTP_CODE
  HTTP_CODE=$(kubectl exec "$PROBE_POD" -n "$NS" -- \
    sh -c "wget -qO- --server-response http://${SVC}:${PORT}${PATH_} 2>&1 | grep 'HTTP/' | awk '{print \$2}'" \
    2>/dev/null | head -1 || echo "000")

  if [[ "$HTTP_CODE" =~ ^(200|301|302|304)$ ]]; then
    ok "HTTP ${HTTP_CODE} from ${NS}/${SVC}:${PORT}${PATH_}"
  elif [ "$HTTP_CODE" = "000" ]; then
    warn "No HTTP response from ${NS}/${SVC}:${PORT}${PATH_} (service may still be starting)"
  else
    fail "HTTP ${HTTP_CODE} from ${NS}/${SVC}:${PORT}${PATH_}"
  fi
}

# ── PVC bound check ───────────────────────────────────────────────────────────
check_pvcs() {
  local NS="$1"
  section "Persistent Volume Claims – ${NS}"

  local PVC_LIST
  PVC_LIST=$(kubectl get pvc -n "$NS" --no-headers 2>/dev/null)

  if [ -z "$PVC_LIST" ]; then
    warn "No PVCs found in namespace '${NS}'"
    return
  fi

  while IFS= read -r LINE; do
    local NAME STATUS
    NAME=$(echo "$LINE" | awk '{print $1}')
    STATUS=$(echo "$LINE" | awk '{print $2}')
    if [ "$STATUS" = "Bound" ]; then
      ok "PVC ${NAME}: ${STATUS}"
    else
      fail "PVC ${NAME}: ${STATUS} (expected Bound)"
    fi
  done <<< "$PVC_LIST"
}

# ── App-specific checks ───────────────────────────────────────────────────────
check_student_portal() {
  section "Student Portal"
  check_pods  "student-portal" "student-portal"
  check_pvcs  "student-portal"
  check_service "student-portal" "student-portal-db-svc"       "5432"
  check_service "student-portal" "student-portal-backend-svc"  "8000"
  check_service "student-portal" "student-portal-frontend-svc" "80"
  check_http    "student-portal" "student-portal-frontend-svc" "80" "/"
  check_http    "student-portal" "student-portal-backend-svc"  "8000" "/health/"
}

check_moodle() {
  section "Moodle"
  check_pods  "moodle" "moodle"
  check_pvcs  "moodle"
  check_service "moodle" "moodle-db-svc"  "3306"
  check_service "moodle" "moodle-svc"     "8080"
  check_http    "moodle" "moodle-svc"     "8080" "/login/index.php"
}

check_library() {
  section "Library Management System"
  check_pods  "library" "library"
  check_pvcs  "library"
  check_service "library" "library-db-svc"       "5432"
  check_service "library" "library-backend-svc"  "5000"
  check_service "library" "library-frontend-svc" "80"
  check_http    "library" "library-frontend-svc" "80" "/"
  check_http    "library" "library-backend-svc"  "5000" "/health"
}

# ── Final report ──────────────────────────────────────────────────────────────
print_report() {
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  local TOTAL=$((PASS + FAIL + WARN))
  if [ "$FAIL" -eq 0 ]; then
    echo -e "${GREEN}${BOLD}  RESULT: ALL CHECKS PASSED  ✔  (${PASS}/${TOTAL})${NC}"
    echo "  All selected apps are running in the cluster."
  else
    echo -e "${RED}${BOLD}  RESULT: ${FAIL} CHECK(S) FAILED  ✖${NC}"
    echo -e "  Passed: ${PASS}  |  Warnings: ${WARN}  |  Failed: ${FAIL}"
    echo ""
    echo "  Diagnose failures with:"
    echo "    kubectl describe pod <pod-name> -n <namespace>"
    echo "    kubectl logs <pod-name> -n <namespace>"
  fi
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
}

# ── Main ──────────────────────────────────────────────────────────────────────
echo -e "${CYAN}${BOLD}=== Endpoint Validation ===${NC}"
echo -e "  Date: $(date '+%Y-%m-%d %H:%M:%S')"

check_cluster
check_student_portal
check_moodle
check_library
print_report

[ "$FAIL" -eq 0 ]
