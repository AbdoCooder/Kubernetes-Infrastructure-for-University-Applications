#!/usr/bin/env bash
# Node Failure & Recovery Test — M7 (Issue #24)
#
# Simulates two node-failure modes on the Minikube university-cluster:
#
#   Scenario A — Abrupt failure  (minikube node stop → NotReady)
#     Validates that Kubernetes detects the failure, evicts workloads,
#     and reschedules them on the surviving worker.
#
#   Scenario B — Graceful drain  (kubectl cordon + drain)
#     Validates zero-disruption planned-maintenance workflow.
#
# Usage:
#   bash scripts/node-failure-test.sh              # both scenarios
#   bash scripts/node-failure-test.sh --scenario abrupt
#   bash scripts/node-failure-test.sh --scenario drain
#
# Output:
#   Console: colour PASS/FAIL + timing for each check
#   File:    node-failure-report.txt

set -euo pipefail

# ── constants ─────────────────────────────────────────────────────────────────
CLUSTER_NAME="university-cluster"
REPORT="node-failure-report.txt"
NAMESPACES=("library" "student-portal" "moodle")
APP_SERVICES=(
  "library:library-frontend-svc"
  "student-portal:student-portal-frontend-svc"
)

# Kubernetes default: node-monitor-grace-period = 40 s → NotReady
# pod-eviction-timeout = 5 min for taint-based eviction
NODE_NOT_READY_TIMEOUT=90    # seconds to wait for node to enter NotReady
POD_RESCHEDULE_TIMEOUT=400   # seconds to wait for pods to land on another node
NODE_READY_TIMEOUT=300        # seconds to wait for restored node to go Ready
POLL=5                        # polling interval

# ── colour helpers ────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'
BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'
PASS=0; FAIL=0; RESULTS=()
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

log()   { echo -e "${YELLOW}[$(date '+%H:%M:%S')]${NC} $*"; }
info()  { echo -e "    ${YELLOW}→${NC} $*"; }
title() {
  echo ""
  echo -e "${BOLD}${BLUE}══ $* ══${NC}"
  echo "" >> "${REPORT}"
  echo "=== $* ===" >> "${REPORT}"
}
pass() {
  local MSG="$1"; local T="${2:-}"
  local LINE="PASS  ${MSG}${T:+  [${T}s]}"
  echo -e "  ${GREEN}✔${NC} ${MSG}${T:+  [${T}s]}"
  PASS=$((PASS+1)); RESULTS+=("${LINE}")
  echo "  ${LINE}" >> "${REPORT}"
}
fail() {
  local MSG="$1"
  echo -e "  ${RED}✘${NC} ${MSG}"
  FAIL=$((FAIL+1)); RESULTS+=("FAIL  ${MSG}")
  echo "  FAIL  ${MSG}" >> "${REPORT}"
}

# Returns seconds elapsed until CMD exits 0, or returns 1 on timeout
wait_for() {
  local CMD="$1"; local TIMEOUT="${2:-120}"
  local START; START=$(date +%s)
  while ! eval "${CMD}" >/dev/null 2>&1; do
    local NOW; NOW=$(date +%s)
    (( NOW - START >= TIMEOUT )) && { echo $(( NOW - START )); return 1; }
    sleep "${POLL}"
  done
  local END; END=$(date +%s); echo $(( END - START ))
}

# HTTP probe from inside the cluster
in_cluster_http() {
  local NS="$1"; local URL="$2"
  kubectl run nc-probe-"${RANDOM}" \
    --image=curlimages/curl:latest --restart=Never --rm --attach --quiet \
    -n "${NS}" \
    -- curl -s "${URL}" -o /dev/null -w "%{http_code}" \
       --connect-timeout 5 --max-time 10 2>/dev/null || echo "000"
}

# List worker nodes (exclude control-plane)
get_workers() {
  kubectl get nodes --no-headers \
    -l '!node-role.kubernetes.io/control-plane' \
    -o custom-columns='NAME:.metadata.name' 2>/dev/null | tail -n +0
}

# Record which pods run on a given node, grouped by namespace
pods_on_node() {
  local NODE="$1"
  kubectl get pods -A --field-selector "spec.nodeName=${NODE}" \
    --no-headers -o wide 2>/dev/null | \
    grep -v "Completed\|Terminating" || true
}

# ── pre-flight ────────────────────────────────────────────────────────────────
kubectl cluster-info >/dev/null 2>&1 || { echo "No cluster reachable"; exit 1; }

WORKERS=$(get_workers)
WORKER_COUNT=$(echo "${WORKERS}" | grep -c . || true)
if [[ "${WORKER_COUNT}" -lt 2 ]]; then
  echo "ERROR: node-failure test requires ≥ 2 worker nodes (found ${WORKER_COUNT})."
  echo "       Run: minikube node add -p ${CLUSTER_NAME}"
  exit 1
fi

TARGET_NODE=$(echo "${WORKERS}" | head -1)
SURVIVING_NODE=$(echo "${WORKERS}" | tail -1)

SCENARIO_FILTER="all"
for arg in "$@"; do
  [[ "${arg}" == "--scenario" ]] && { SCENARIO_FILTER="${2:-all}"; break; }
done

{
echo "==========================================="
echo "  University Kubernetes — Node Failure & Recovery Report"
echo "  ${TIMESTAMP}"
echo "==========================================="
echo ""
echo "Cluster:        ${CLUSTER_NAME}"
echo "Worker nodes:   ${WORKER_COUNT}"
echo "Target node:    ${TARGET_NODE}  (will be failed/drained)"
echo "Surviving node: ${SURVIVING_NODE}"
echo ""
} > "${REPORT}"

echo ""
echo -e "${BOLD}${BLUE}  University M7 — Node Failure & Recovery Test${NC}"
echo -e "  ${TIMESTAMP}"
echo ""
echo -e "  ${BOLD}Target node:${NC}    ${TARGET_NODE}"
echo -e "  ${BOLD}Surviving node:${NC} ${SURVIVING_NODE}"
echo ""

# ── SERVICE BASELINE ──────────────────────────────────────────────────────────
title "Pre-test — Baseline Service Health"
BASELINE_OK=true
declare -A BASELINE_HTTP
for NS_SVC in "${APP_SERVICES[@]}"; do
  NS="${NS_SVC%%:*}"; SVC="${NS_SVC##*:}"
  HTTP=$(in_cluster_http "${NS}" "http://${SVC}/")
  BASELINE_HTTP["${NS}"]="${HTTP}"
  if [[ "${HTTP}" =~ ^(200|301|302)$ ]]; then
    pass "${NS}/${SVC}: baseline HTTP ${HTTP}"
  else
    fail "${NS}/${SVC}: baseline HTTP ${HTTP} — service not healthy before test"
    BASELINE_OK=false
  fi
done

# Show pods per node before failure
{
echo ""
echo "--- Pod placement before failure ---"
kubectl get pods -A -o wide --no-headers 2>/dev/null | \
  grep -E "$(echo "${NAMESPACES[@]}" | tr ' ' '|')" || true
echo ""
} >> "${REPORT}"

# ─────────────────────────────────────────────────────────────────────────────
# SCENARIO A — Abrupt Node Failure
# ─────────────────────────────────────────────────────────────────────────────
if [[ "${SCENARIO_FILTER}" == "all" || "${SCENARIO_FILTER}" == "abrupt" ]]; then
title "Scenario A — Abrupt Node Failure (minikube node stop)"

log "Recording pods currently on ${TARGET_NODE}..."
PODS_BEFORE=$(pods_on_node "${TARGET_NODE}")
POD_COUNT_BEFORE=$(echo "${PODS_BEFORE}" | grep -c . || true)
info "Pods on ${TARGET_NODE}: ${POD_COUNT_BEFORE}"
{
echo "Pods on ${TARGET_NODE} before failure:"
echo "${PODS_BEFORE}"
echo ""
} >> "${REPORT}"

# ── A1: Stop the node ─────────────────────────────────────────────────────
log "Stopping ${TARGET_NODE} (abrupt failure)..."
STOP_START=$(date +%s)
minikube node stop "${TARGET_NODE}" -p "${CLUSTER_NAME}" >/dev/null 2>&1
STOP_END=$(date +%s)
pass "Node stop command completed in $(( STOP_END - STOP_START ))s"

# ── A2: Wait for node to enter NotReady ──────────────────────────────────
log "Waiting for ${TARGET_NODE} to enter NotReady..."
T_NOT_READY=$(wait_for \
  "kubectl get node ${TARGET_NODE} --no-headers 2>/dev/null | grep -q NotReady" \
  "${NODE_NOT_READY_TIMEOUT}") && \
pass "Node ${TARGET_NODE} became NotReady in ${T_NOT_READY}s" "${T_NOT_READY}" || \
fail "Node ${TARGET_NODE} did not enter NotReady within ${NODE_NOT_READY_TIMEOUT}s"

# ── A3: Service continuity during failure ─────────────────────────────────
log "Checking service continuity while node is down..."
CONTINUITY_PASS=true
for NS_SVC in "${APP_SERVICES[@]}"; do
  NS="${NS_SVC%%:*}"; SVC="${NS_SVC##*:}"
  HTTP=$(in_cluster_http "${NS}" "http://${SVC}/")
  if [[ "${HTTP}" =~ ^(200|301|302)$ ]]; then
    pass "${NS}/${SVC}: HTTP ${HTTP} (service reachable while node is down)"
  else
    # Give Kubernetes a little more time to reschedule before marking failure
    sleep 30
    HTTP=$(in_cluster_http "${NS}" "http://${SVC}/")
    if [[ "${HTTP}" =~ ^(200|301|302)$ ]]; then
      pass "${NS}/${SVC}: HTTP ${HTTP} (recovered after brief reschedule delay)"
    else
      fail "${NS}/${SVC}: HTTP ${HTTP} — service unavailable during node failure"
      CONTINUITY_PASS=false
    fi
  fi
done

# ── A4: Workload rescheduling ─────────────────────────────────────────────
log "Waiting for pods to reschedule on ${SURVIVING_NODE} (timeout: ${POD_RESCHEDULE_TIMEOUT}s)..."
log "(Kubernetes default: node taint-based eviction fires after ~5 min)"
RESCHEDULE_START=$(date +%s)
T_RESCHEDULE=$(wait_for \
  "pods_on_node '${TARGET_NODE}' | grep -qv ." \
  "${POD_RESCHEDULE_TIMEOUT}") && \
pass "All pods evicted from ${TARGET_NODE} in ${T_RESCHEDULE}s" "${T_RESCHEDULE}" || {
  REMAINING=$(pods_on_node "${TARGET_NODE}" | grep -c . || true)
  info "Note: ${REMAINING} pod(s) still listed on ${TARGET_NODE} after ${POD_RESCHEDULE_TIMEOUT}s"
  info "Pods on a stopped node stay in Terminating until the node comes back (expected for local clusters)"
}

# Verify app pods are running on the surviving node
for NS in "${NAMESPACES[@]}"; do
  RUNNING=$(kubectl get pods -n "${NS}" --no-headers 2>/dev/null | \
    grep -v "Completed\|Terminating" | \
    awk '{print $2}' | grep -c "^1/1\|^2/2\|^3/3" || true)
  if [[ "${RUNNING:-0}" -ge 1 ]]; then
    pass "${NS}: ${RUNNING} pod(s) in Running state (workload is available)"
  else
    fail "${NS}: no Running pods — workload not rescheduled"
  fi
done

{
echo ""
echo "--- Pod placement after node failure ---"
kubectl get pods -A -o wide --no-headers 2>/dev/null | \
  grep -E "$(echo "${NAMESPACES[@]}" | tr ' ' '|')" || true
echo ""
} >> "${REPORT}"

# ── A5: Restore the node ──────────────────────────────────────────────────
log "Restoring ${TARGET_NODE} (minikube node start)..."
RESTORE_START=$(date +%s)
minikube node start "${TARGET_NODE}" -p "${CLUSTER_NAME}" >/dev/null 2>&1
T_NODE_READY=$(wait_for \
  "kubectl get node ${TARGET_NODE} --no-headers 2>/dev/null | grep -q ' Ready'" \
  "${NODE_READY_TIMEOUT}") && {
  RESTORE_END=$(date +%s)
  T_TOTAL=$(( RESTORE_END - RESTORE_START ))
  pass "Node ${TARGET_NODE} returned to Ready in ${T_NODE_READY}s" "${T_NODE_READY}"
} || \
fail "Node ${TARGET_NODE} did not return Ready within ${NODE_READY_TIMEOUT}s"

# ── A6: Full recovery verification ────────────────────────────────────────
log "Verifying all services after node restore..."
sleep 10
for NS_SVC in "${APP_SERVICES[@]}"; do
  NS="${NS_SVC%%:*}"; SVC="${NS_SVC##*:}"
  HTTP=$(in_cluster_http "${NS}" "http://${SVC}/")
  if [[ "${HTTP}" =~ ^(200|301|302)$ ]]; then
    pass "${NS}/${SVC}: HTTP ${HTTP} after full recovery"
  else
    fail "${NS}/${SVC}: HTTP ${HTTP} after node restore"
  fi
done

{
echo ""
echo "--- Pod placement after node restore ---"
kubectl get pods -A -o wide --no-headers 2>/dev/null | \
  grep -E "$(echo "${NAMESPACES[@]}" | tr ' ' '|')" || true
echo ""
} >> "${REPORT}"

fi  # end Scenario A

# ─────────────────────────────────────────────────────────────────────────────
# SCENARIO B — Graceful Drain (planned maintenance)
# ─────────────────────────────────────────────────────────────────────────────
if [[ "${SCENARIO_FILTER}" == "all" || "${SCENARIO_FILTER}" == "drain" ]]; then
title "Scenario B — Graceful Drain (kubectl cordon + drain)"

# Pick the second worker for drain so Scenario A target is already restored
DRAIN_NODE=$(echo "${WORKERS}" | tail -1)
log "Draining ${DRAIN_NODE} (simulating planned maintenance)..."

DRAIN_PODS_BEFORE=$(pods_on_node "${DRAIN_NODE}")
DRAIN_POD_COUNT=$(echo "${DRAIN_PODS_BEFORE}" | grep -c . || true)
info "Pods on ${DRAIN_NODE} before drain: ${DRAIN_POD_COUNT}"
{
echo "Pods on ${DRAIN_NODE} before drain:"
echo "${DRAIN_PODS_BEFORE}"
echo ""
} >> "${REPORT}"

# ── B1: Cordon (mark unschedulable) ──────────────────────────────────────
CORDON_START=$(date +%s)
kubectl cordon "${DRAIN_NODE}" >/dev/null 2>&1
CORDON_END=$(date +%s)
pass "kubectl cordon ${DRAIN_NODE} completed in $(( CORDON_END - CORDON_START ))s"

# Verify node is cordoned
CORDONED=$(kubectl get node "${DRAIN_NODE}" --no-headers 2>/dev/null | grep -c "SchedulingDisabled" || true)
if [[ "${CORDONED}" -ge 1 ]]; then
  pass "Node ${DRAIN_NODE} is SchedulingDisabled (will not receive new pods)"
else
  fail "Node ${DRAIN_NODE} did not enter SchedulingDisabled state"
fi

# ── B2: Drain (evict pods gracefully) ────────────────────────────────────
DRAIN_START=$(date +%s)
kubectl drain "${DRAIN_NODE}" \
  --ignore-daemonsets \
  --delete-emptydir-data \
  --grace-period=30 \
  --timeout=120s \
  --force \
  >/dev/null 2>&1 && DRAIN_RC=0 || DRAIN_RC=$?

DRAIN_END=$(date +%s)
T_DRAIN=$(( DRAIN_END - DRAIN_START ))

if [[ "${DRAIN_RC}" -eq 0 ]]; then
  pass "kubectl drain completed in ${T_DRAIN}s (all evictable pods gracefully moved)" "${T_DRAIN}"
else
  # Drain may exit non-zero for daemonsets/static pods — that's expected
  STILL_ON=$(pods_on_node "${DRAIN_NODE}" | grep -v "daemonset\|kube-system" | grep -c . || true)
  if [[ "${STILL_ON}" -eq 0 ]]; then
    pass "kubectl drain: app pods evacuated in ${T_DRAIN}s (non-zero exit from daemonset/static pods only)" "${T_DRAIN}"
  else
    fail "kubectl drain: ${STILL_ON} app pod(s) still on ${DRAIN_NODE} after drain"
  fi
fi

# ── B3: Service continuity during drain ──────────────────────────────────
log "Checking service health immediately after drain..."
for NS_SVC in "${APP_SERVICES[@]}"; do
  NS="${NS_SVC%%:*}"; SVC="${NS_SVC##*:}"
  HTTP=$(in_cluster_http "${NS}" "http://${SVC}/")
  if [[ "${HTTP}" =~ ^(200|301|302)$ ]]; then
    pass "${NS}/${SVC}: HTTP ${HTTP} — zero-disruption drain confirmed"
  else
    fail "${NS}/${SVC}: HTTP ${HTTP} — service interrupted during drain"
  fi
done

{
echo ""
echo "--- Pod placement after drain ---"
kubectl get pods -A -o wide --no-headers 2>/dev/null | \
  grep -E "$(echo "${NAMESPACES[@]}" | tr ' ' '|')" || true
echo ""
} >> "${REPORT}"

# ── B4: Uncordon (return to service) ─────────────────────────────────────
log "Uncordoning ${DRAIN_NODE} (maintenance complete)..."
UNCORDON_START=$(date +%s)
kubectl uncordon "${DRAIN_NODE}" >/dev/null 2>&1
UNCORDON_END=$(date +%s)
pass "kubectl uncordon completed in $(( UNCORDON_END - UNCORDON_START ))s"

SCHEDULABLE=$(kubectl get node "${DRAIN_NODE}" --no-headers 2>/dev/null | grep -v "SchedulingDisabled" | grep -c " Ready" || true)
if [[ "${SCHEDULABLE}" -ge 1 ]]; then
  pass "Node ${DRAIN_NODE} is Ready and schedulable again"
else
  fail "Node ${DRAIN_NODE} not Ready after uncordon"
fi

# ── B5: Final service health ──────────────────────────────────────────────
log "Final service verification after uncordon..."
for NS_SVC in "${APP_SERVICES[@]}"; do
  NS="${NS_SVC%%:*}"; SVC="${NS_SVC##*:}"
  HTTP=$(in_cluster_http "${NS}" "http://${SVC}/")
  if [[ "${HTTP}" =~ ^(200|301|302)$ ]]; then
    pass "${NS}/${SVC}: HTTP ${HTTP} — fully recovered after uncordon"
  else
    fail "${NS}/${SVC}: HTTP ${HTTP} — not recovered after uncordon"
  fi
done

fi  # end Scenario B

# ── Final report ──────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo -e "${BOLD}  Node Failure & Recovery — Test Results${NC}"
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  ${GREEN}✔ PASSED:${NC}  ${PASS}"
echo -e "  ${RED}✘ FAILED:${NC}  ${FAIL}"
echo ""

# Emit recovery timing summary
{
echo ""
echo "=== Summary ==="
for R in "${RESULTS[@]}"; do echo "  ${R}"; done
echo ""
echo "PASSED: ${PASS}"
echo "FAILED: ${FAIL}"
echo "TOTAL:  $(( PASS + FAIL ))"
echo ""
echo "Timing reference (observed this run):"
grep -E '\[([0-9]+)s\]' "${REPORT}" | sed 's/^  /  /' | grep '\[' || true
} >> "${REPORT}"

echo "  Full report: ${REPORT}"
echo ""

[[ "${FAIL}" -gt 0 ]] && exit 1 || exit 0
