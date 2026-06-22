#!/usr/bin/env bash
# M5 Chaos & Resilience Test Suite
#
# Validates self-healing and alert firing behaviour across all three
# university applications. Each scenario: injects a fault, measures
# recovery time, verifies the system returns to healthy state, and
# records PASS/FAIL with evidence.
#
# Usage:
#   bash scripts/chaos-test.sh                    # all scenarios
#   bash scripts/chaos-test.sh --scenario pods    # pod self-healing only
#   bash scripts/chaos-test.sh --scenario db      # database resilience
#   bash scripts/chaos-test.sh --scenario net     # network partition
#   bash scripts/chaos-test.sh --scenario rolling # rolling update / rollback
#   bash scripts/chaos-test.sh --scenario stress  # resource exhaustion
#   bash scripts/chaos-test.sh --scenario alerts  # alert firing validation
#   bash scripts/chaos-test.sh --scenario cascade # multi-component cascade
#
# Output:
#   Console: colour PASS/FAIL + recovery time per test
#   File:    chaos-test-report.txt (created/appended each run)
set -euo pipefail

# ── Colours & bookkeeping ─────────────────────────────────────────────────────
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'
BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'
PASS=0; FAIL=0; RESULTS=()
REPORT="chaos-test-report.txt"
SCENARIO_FILTER="${2:-all}"
for arg in "$@"; do
  [[ "$arg" == "--scenario" ]] && { SCENARIO_FILTER="${2:-all}"; break; }
done

pass() {
  local T="${2:-}"
  local MSG="$1${T:+  [${T}s]}"
  echo -e "  ${GREEN}✔${NC} ${MSG}"
  PASS=$((PASS+1))
  RESULTS+=("PASS  ${MSG}")
}
fail() {
  local MSG="$1"
  echo -e "  ${RED}✘${NC} ${MSG}"
  FAIL=$((FAIL+1))
  RESULTS+=("FAIL  ${MSG}")
}
info()  { echo -e "    ${YELLOW}→${NC} $*"; }
title() {
  echo ""
  echo -e "${BOLD}${BLUE}══ $* ══${NC}"
  echo "" >> "${REPORT}"
  echo "=== $* ===" >> "${REPORT}"
}

run_scenario() { [[ "${SCENARIO_FILTER}" == "all" ]] || [[ "${SCENARIO_FILTER}" == "$1" ]]; }

# Measure seconds until a condition becomes true (max timeout)
wait_for() {
  local DESC="$1"; local CMD="$2"; local TIMEOUT="${3:-120}"
  local START; START=$(date +%s)
  while ! eval "${CMD}" >/dev/null 2>&1; do
    local NOW; NOW=$(date +%s)
    if (( NOW - START >= TIMEOUT )); then
      echo $(( NOW - START ))
      return 1
    fi
    sleep 3
  done
  local END; END=$(date +%s)
  echo $(( END - START ))
  return 0
}

# Check that all pods in a namespace are Running
all_pods_running() {
  local NS="$1"
  local NOT_RUNNING
  NOT_RUNNING=$(kubectl get pods -n "${NS}" --no-headers 2>/dev/null | \
    grep -v -E "Running|Completed" | wc -l)
  [[ "${NOT_RUNNING}" -eq 0 ]]
}

# Get the name of the first running pod matching a label selector
get_pod() {
  local NS="$1"; local LABEL="$2"
  kubectl get pod -n "${NS}" -l "${LABEL}" \
    --field-selector=status.phase=Running \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo ""
}

# HTTP GET from inside the cluster; prints status code
in_cluster_http() {
  local NS="$1"; local URL="$2"
  kubectl run chaos-curl-"${RANDOM}" \
    --image=curlimages/curl:latest \
    --restart=Never --rm --attach --quiet \
    -n "${NS}" \
    -- curl -s "${URL}" -o /dev/null -w "%{http_code}" \
       --connect-timeout 5 --max-time 10 2>/dev/null || echo "000"
}

kubectl cluster-info >/dev/null 2>&1 || { echo "No cluster reachable"; exit 1; }

{
echo "==========================================="
echo " University M5 Chaos & Resilience Report"
echo " $(date)"
echo "==========================================="
} > "${REPORT}"

echo ""
echo -e "${BOLD}${BLUE}  University M5 — Chaos & Resilience Test${NC}"
echo -e "  $(date)"
echo ""

# ── SCENARIO 1: Pod Self-Healing ──────────────────────────────────────────────
if run_scenario pods; then
title "Scenario 1 — Pod Self-Healing (Deployments restart deleted pods)"

for NS_LABEL in \
  "library:app=library,app.kubernetes.io/component=frontend" \
  "library:app=library,app.kubernetes.io/component=backend" \
  "student-portal:app=student-portal,app.kubernetes.io/component=frontend" \
  "student-portal:app=student-portal,app.kubernetes.io/component=backend" \
  "moodle:app=moodle,app.kubernetes.io/component=app"; do

  NS="${NS_LABEL%%:*}"
  LABEL="${NS_LABEL##*:}"
  COMPONENT="${LABEL##*=}"   # e.g. "frontend"

  POD=$(get_pod "${NS}" "${LABEL}")
  if [[ -z "${POD}" ]]; then
    fail "${NS}/${COMPONENT}: no running pod found — app may not be deployed"
    continue
  fi

  info "Deleting ${POD} in ${NS}..."
  kubectl delete pod "${POD}" -n "${NS}" --grace-period=0 --force >/dev/null 2>&1

  ELAPSED=$(wait_for \
    "${NS}/${COMPONENT} ready" \
    "kubectl get pods -n ${NS} -l '${LABEL}' --field-selector=status.phase=Running --no-headers 2>/dev/null | grep -q ." \
    90) && \
  pass "${NS}/${COMPONENT}: new pod Ready in ${ELAPSED}s (self-healing confirmed)" "${ELAPSED}" || \
  fail "${NS}/${COMPONENT}: pod did not restart within 90s"
done
fi

# ── SCENARIO 2: Database StatefulSet Resilience ───────────────────────────────
if run_scenario db; then
title "Scenario 2 — Database StatefulSet Resilience"

for STS_NS in "library-db:library" "student-portal-db:student-portal" "moodle-db:moodle"; do
  STS="${STS_NS%%:*}"
  NS="${STS_NS##*:}"

  # Record the pod name before deletion
  DB_POD=$(kubectl get pod -n "${NS}" -l "component=db" \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
  if [[ -z "${DB_POD}" ]]; then
    fail "${NS}/${STS}: DB pod not found"
    continue
  fi

  info "Deleting DB pod ${DB_POD} in ${NS}..."
  kubectl delete pod "${DB_POD}" -n "${NS}" --grace-period=0 --force >/dev/null 2>&1

  # StatefulSet must recreate the pod with the same ordinal (pod-0)
  NEW_POD="${STS}-0"
  ELAPSED=$(wait_for \
    "${NS}/${STS}-0 Ready" \
    "kubectl get pod ${NEW_POD} -n ${NS} -o jsonpath='{.status.phase}' 2>/dev/null | grep -q Running" \
    120) && \
  pass "${NS}/${STS}: pod ${NEW_POD} restarted in ${ELAPSED}s" || \
  fail "${NS}/${STS}: pod ${NEW_POD} did not restart within 120s"

  # Wait for DB to be accepting connections (readiness probe)
  ELAPSED2=$(wait_for \
    "${NS}/${STS}-0 container Ready" \
    "kubectl get pod ${NEW_POD} -n ${NS} -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null | grep -q true" \
    90) && \
  pass "${NS}/${STS}: DB accepting connections in ${ELAPSED2}s after restart" || \
  fail "${NS}/${STS}: DB container not Ready within 90s"
done

# Data persistence sub-test (write before kill, verify after restart)
info "Data persistence: writing marker row to library-db before pod deletion..."
MARKER="chaos_$(date +%s)"
if kubectl exec library-db-0 -n library -- \
  psql -U lib_user -d library_db -c \
  "CREATE TABLE IF NOT EXISTS _chaos_test (marker TEXT, ts TIMESTAMP DEFAULT NOW()); INSERT INTO _chaos_test VALUES ('${MARKER}', NOW());" \
  >/dev/null 2>&1; then

  info "Deleting library-db-0 while write was just committed..."
  kubectl delete pod library-db-0 -n library --grace-period=0 --force >/dev/null 2>&1
  wait_for "library-db-0 Running" \
    "kubectl get pod library-db-0 -n library -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null | grep -q true" 120 >/dev/null 2>&1 || true

  FOUND=$(kubectl exec library-db-0 -n library -- \
    psql -U lib_user -d library_db -tAc \
    "SELECT COUNT(*) FROM _chaos_test WHERE marker='${MARKER}';" 2>/dev/null | tr -d '[:space:]' || echo "0")

  if [[ "${FOUND:-0}" -ge 1 ]]; then
    pass "Data persistence: committed row survived pod kill + restart"
    kubectl exec library-db-0 -n library -- \
      psql -U lib_user -d library_db -c \
      "DELETE FROM _chaos_test WHERE marker='${MARKER}';" >/dev/null 2>&1 || true
  else
    fail "Data persistence: row NOT found after pod restart — data loss detected!"
  fi
else
  fail "Data persistence: could not write test row to library-db"
fi
fi

# ── SCENARIO 3: Network Partition ─────────────────────────────────────────────
if run_scenario net; then
title "Scenario 3 — Network Partition (block frontend→backend path)"

for NS in library student-portal; do
  FRONTEND_SVC="library-frontend-svc"
  [[ "${NS}" == "student-portal" ]] && FRONTEND_SVC="student-portal-frontend-svc"

  # Baseline: frontend is reachable before chaos
  HTTP_BEFORE=$(in_cluster_http "${NS}" "http://${FRONTEND_SVC}/")
  if [[ "${HTTP_BEFORE}" =~ ^(200|301|302)$ ]]; then
    pass "${NS}: baseline frontend → HTTP ${HTTP_BEFORE} (healthy before chaos)"
  else
    info "${NS}: frontend returned ${HTTP_BEFORE} before chaos — skipping partition test"
    continue
  fi

  # Inject: block all ingress to the backend
  info "${NS}: applying chaos NetworkPolicy (blocking backend ingress)..."
  kubectl apply -f manifests/chaos/network-delay-policy.yaml -n "${NS}" >/dev/null 2>&1
  sleep 5   # allow policy to propagate

  # Observe: the frontend should still serve HTML (nginx serves its own content)
  # but any API call that hits the backend should fail
  HTTP_CHAOS=$(in_cluster_http "${NS}" "http://${FRONTEND_SVC}/")
  if [[ "${HTTP_CHAOS}" =~ ^(200|301|302)$ ]]; then
    pass "${NS}: frontend still serves static content during backend partition (HTTP ${HTTP_CHAOS})"
  else
    fail "${NS}: frontend unreachable during backend partition (HTTP ${HTTP_CHAOS})"
  fi

  # Recover: remove the chaos policy
  info "${NS}: removing chaos NetworkPolicy (restoring connectivity)..."
  kubectl delete -f manifests/chaos/network-delay-policy.yaml -n "${NS}" >/dev/null 2>&1 || true
  sleep 3

  # Verify recovery
  HTTP_AFTER=$(in_cluster_http "${NS}" "http://${FRONTEND_SVC}/")
  if [[ "${HTTP_AFTER}" =~ ^(200|301|302)$ ]]; then
    pass "${NS}: frontend recovered after network partition removed (HTTP ${HTTP_AFTER})"
  else
    fail "${NS}: frontend still unavailable after policy removed (HTTP ${HTTP_AFTER})"
  fi
done
fi

# ── SCENARIO 4: Rolling Update and Rollback ───────────────────────────────────
if run_scenario rolling; then
title "Scenario 4 — Rolling Update with Bad Image → Automatic Rollback"

NS="library"
DEPLOY=$(kubectl get deployment -n "${NS}" -l "app.kubernetes.io/component=backend" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

if [[ -z "${DEPLOY}" ]]; then
  fail "library backend Deployment not found — skipping rolling update test"
else
  # Save the current image
  GOOD_IMAGE=$(kubectl get deployment "${DEPLOY}" -n "${NS}" \
    -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)
  info "Current image: ${GOOD_IMAGE}"

  # Inject: set a bad image tag
  BAD_IMAGE="${GOOD_IMAGE%%:*}:chaos-nonexistent-tag"
  info "Deploying bad image: ${BAD_IMAGE}..."
  kubectl set image deployment/"${DEPLOY}" \
    "*=${BAD_IMAGE}" -n "${NS}" >/dev/null 2>&1

  # Observe: rollout should stall (ImagePullBackOff / ErrImagePull)
  sleep 15
  STALLED=$(kubectl get pods -n "${NS}" -l "app.kubernetes.io/component=backend" \
    --no-headers 2>/dev/null | grep -E "ErrImagePull|ImagePullBackOff|Pending" | wc -l)
  if [[ "${STALLED}" -ge 1 ]]; then
    pass "${NS}/backend: bad-image rollout stalled as expected (${STALLED} pod(s) in error state)"
  else
    info "${NS}/backend: bad image did not produce stalled pods yet (may need more time)"
  fi

  # Old pods should still be Running (rolling update — never kill old until new is ready)
  STILL_RUNNING=$(kubectl get pods -n "${NS}" -l "app.kubernetes.io/component=backend" \
    --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
  if [[ "${STILL_RUNNING}" -ge 1 ]]; then
    pass "${NS}/backend: ${STILL_RUNNING} old pod(s) still serving traffic during bad rollout"
  else
    fail "${NS}/backend: all pods gone during bad rollout — service disruption!"
  fi

  # Rollback to the previous revision
  info "Rolling back ${DEPLOY} to previous revision..."
  kubectl rollout undo deployment/"${DEPLOY}" -n "${NS}" >/dev/null 2>&1

  ELAPSED=$(wait_for \
    "${NS}/${DEPLOY} rollout complete" \
    "kubectl rollout status deployment/${DEPLOY} -n ${NS} --timeout=10s" \
    120) && \
  pass "${NS}/backend: rollback completed in ${ELAPSED}s" || \
  fail "${NS}/backend: rollback did not complete within 120s"

  # Verify the good image is back
  CURRENT_IMAGE=$(kubectl get deployment "${DEPLOY}" -n "${NS}" \
    -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null)
  if [[ "${CURRENT_IMAGE}" == "${GOOD_IMAGE}" ]]; then
    pass "${NS}/backend: image restored to ${GOOD_IMAGE}"
  else
    fail "${NS}/backend: image after rollback is ${CURRENT_IMAGE} (expected ${GOOD_IMAGE})"
  fi
fi
fi

# ── SCENARIO 5: Resource Exhaustion ──────────────────────────────────────────
if run_scenario stress; then
title "Scenario 5 — Resource Exhaustion (CPU + memory stress)"

for NS in library student-portal; do
  info "Launching CPU stress job in ${NS}..."
  # Clean up any previous run
  kubectl delete job cpu-stress -n "${NS}" >/dev/null 2>&1 || true

  # Deploy the stress job
  kubectl apply -f manifests/chaos/cpu-stress.yaml -n "${NS}" >/dev/null 2>&1

  sleep 20  # let the job run

  # Verify no app pods were evicted or restarted due to stress in the same namespace
  EVICTED=$(kubectl get pods -n "${NS}" --no-headers 2>/dev/null | \
    grep -E "Evicted|OOMKilled" | grep -v "cpu-stress" | wc -l)
  if [[ "${EVICTED}" -eq 0 ]]; then
    pass "${NS}: no app pods evicted or OOMKilled during CPU stress"
  else
    fail "${NS}: ${EVICTED} app pod(s) evicted during CPU stress — resource limits too loose"
  fi

  # Cleanup
  kubectl delete job cpu-stress -n "${NS}" >/dev/null 2>&1 || true

  # Memory stress
  info "Launching memory stress job in ${NS}..."
  kubectl delete job memory-stress -n "${NS}" >/dev/null 2>&1 || true
  kubectl apply -f manifests/chaos/memory-stress.yaml -n "${NS}" >/dev/null 2>&1
  sleep 20

  EVICTED=$(kubectl get pods -n "${NS}" --no-headers 2>/dev/null | \
    grep -E "Evicted|OOMKilled" | grep -v "memory-stress" | wc -l)
  if [[ "${EVICTED}" -eq 0 ]]; then
    pass "${NS}: no app pods OOMKilled during memory stress"
  else
    fail "${NS}: ${EVICTED} app pod(s) OOMKilled during memory stress — increase limits or reduce stress"
  fi

  kubectl delete job memory-stress -n "${NS}" >/dev/null 2>&1 || true
done
fi

# ── SCENARIO 6: Alert Firing Validation ───────────────────────────────────────
if run_scenario alerts; then
title "Scenario 6 — Alert Firing Validation"

# Check that Prometheus and Alertmanager are reachable
if ! kubectl get namespace monitoring >/dev/null 2>&1; then
  fail "monitoring namespace missing — run: bash scripts/setup-monitoring.sh"
else
  # Probe Prometheus for pending/firing alerts
  kubectl port-forward svc/kube-prometheus-stack-prometheus 29090:9090 \
    -n monitoring >/dev/null 2>&1 &
  PF_PID=$!
  sleep 4

  # Prometheus health
  PROM_HEALTH=$(curl -s http://localhost:29090/-/healthy \
    -o /dev/null -w "%{http_code}" --connect-timeout 5 2>/dev/null || echo "000")
  if [[ "${PROM_HEALTH}" == "200" ]]; then
    pass "Prometheus API is healthy (HTTP 200)"
  else
    fail "Prometheus API not reachable (HTTP ${PROM_HEALTH})"
  fi

  # How many alerting rules are loaded?
  RULE_COUNT=$(curl -s 'http://localhost:29090/api/v1/rules?type=alert' 2>/dev/null | \
    jq '[.data.groups[].rules[] | select(.type=="alerting")] | length' 2>/dev/null || echo "0")
  if [[ "${RULE_COUNT:-0}" -gt 0 ]]; then
    pass "Prometheus has ${RULE_COUNT} alerting rules loaded"
  else
    fail "Prometheus has no alerting rules (expected university-app-alerts)"
  fi

  # Verify university-specific rule group is present
  UNIV_RULES=$(curl -s 'http://localhost:29090/api/v1/rules?type=alert' 2>/dev/null | \
    jq '.data.groups[].name' 2>/dev/null | grep -c "university" || echo "0")
  if [[ "${UNIV_RULES:-0}" -gt 0 ]]; then
    pass "University-specific rule groups found (${UNIV_RULES} groups)"
  else
    fail "No university.* rule groups found — was alerting-rules.yaml applied?"
  fi

  kill "${PF_PID}" 2>/dev/null || true

  # Trigger a real alert: delete a DB pod and verify the alert fires
  title "Scenario 6a — UniversityDatabaseDown alert"
  info "Deleting library-db-0 to trigger UniversityDatabaseDown alert..."
  kubectl delete pod library-db-0 -n library --grace-period=0 --force >/dev/null 2>&1

  # Poll Alertmanager for 3 minutes for the firing alert
  kubectl port-forward svc/kube-prometheus-stack-alertmanager 29093:9093 \
    -n monitoring >/dev/null 2>&1 &
  AM_PID=$!
  sleep 5

  ALERT_FIRED=false
  for i in $(seq 1 20); do
    FIRING=$(curl -s 'http://localhost:29093/api/v2/alerts?active=true' 2>/dev/null | \
      jq -r '.[].labels.alertname' 2>/dev/null | grep -c "UniversityDatabase" || echo "0")
    if [[ "${FIRING:-0}" -gt 0 ]]; then
      ALERT_FIRED=true
      break
    fi
    info "Waiting for alert... (${i}/20, ~${i}0s elapsed)"
    sleep 10
  done

  kill "${AM_PID}" 2>/dev/null || true

  if ${ALERT_FIRED}; then
    pass "UniversityDatabaseDown alert fired in Alertmanager"
  else
    info "Alert did not appear in Alertmanager within 200s (may still be in 'pending' state)"
    info "Check Prometheus: http://localhost:29090/alerts"
    fail "UniversityDatabaseDown did not fire within 200s (2-minute 'for' window + propagation)"
  fi

  # Wait for DB to recover so later tests still work
  wait_for "library-db-0 recovered" \
    "kubectl get pod library-db-0 -n library -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null | grep -q true" \
    120 >/dev/null 2>&1 || true
fi
fi

# ── SCENARIO 7: Cascading Failure ─────────────────────────────────────────────
if run_scenario cascade; then
title "Scenario 7 — Cascading Failure: DB down → app degraded → DB up → full recovery"

NS="student-portal"
DB_STS="student-portal-db"
FRONTEND_SVC="student-portal-frontend-svc"

# Baseline
HTTP_BASE=$(in_cluster_http "${NS}" "http://${FRONTEND_SVC}/")
info "Baseline: student-portal frontend → HTTP ${HTTP_BASE}"

# Inject: delete the database pod
DB_POD=$(kubectl get pod -n "${NS}" -l "component=db" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
if [[ -z "${DB_POD}" ]]; then
  fail "student-portal DB pod not found — skipping cascade test"
else
  info "Killing ${DB_POD} (simulating DB crash)..."
  kubectl delete pod "${DB_POD}" -n "${NS}" --grace-period=0 --force >/dev/null 2>&1

  # Observe: frontend should still serve (it's a SPA, static files are fine)
  sleep 5
  HTTP_DOWN=$(in_cluster_http "${NS}" "http://${FRONTEND_SVC}/")
  if [[ "${HTTP_DOWN}" =~ ^(200|301|302)$ ]]; then
    pass "Cascade: frontend still serves static content while DB is down (HTTP ${HTTP_DOWN})"
  else
    fail "Cascade: frontend unavailable while DB is down (HTTP ${HTTP_DOWN})"
  fi

  # Watch the DB pod recreate
  info "Waiting for DB StatefulSet to recreate the pod..."
  ELAPSED=$(wait_for \
    "student-portal-db-0 Ready" \
    "kubectl get pod student-portal-db-0 -n ${NS} -o jsonpath='{.status.containerStatuses[0].ready}' 2>/dev/null | grep -q true" \
    120) && \
  pass "Cascade: DB pod recreated in ${ELAPSED}s — StatefulSet self-healed" || \
  fail "Cascade: DB pod did not restart within 120s"

  # Verify full recovery — API should be working again
  sleep 10
  HTTP_RECOVERED=$(in_cluster_http "${NS}" "http://${FRONTEND_SVC}/")
  if [[ "${HTTP_RECOVERED}" =~ ^(200|301|302)$ ]]; then
    pass "Cascade: full recovery — frontend HTTP ${HTTP_RECOVERED} after DB restart"
  else
    fail "Cascade: service not recovered after DB restart (HTTP ${HTTP_RECOVERED})"
  fi
fi
fi

# ── Final report ──────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo -e "${BOLD}  Chaos & Resilience Test Results${NC}"
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  ${GREEN}✔ PASSED:${NC}  ${PASS}"
echo -e "  ${RED}✘ FAILED:${NC}  ${FAIL}"
TOTAL=$((PASS + FAIL))
echo ""
echo "  Total:    ${TOTAL}"
echo ""

{
echo ""
echo "=== Summary ==="
for R in "${RESULTS[@]}"; do echo "  ${R}"; done
echo ""
echo "PASSED: ${PASS}"
echo "FAILED: ${FAIL}"
echo "TOTAL:  ${TOTAL}"
} >> "${REPORT}"

if [[ "${FAIL}" -gt 0 ]]; then
  echo -e "${RED}${BOLD}  Failed scenarios:${NC}"
  for R in "${RESULTS[@]}"; do
    [[ "$R" == FAIL* ]] && echo -e "  ${RED}✘${NC} ${R#FAIL  }"
  done
  echo ""
  echo "  Full report: ${REPORT}"
  echo "  Update DEFECTS.md with any new findings."
  echo ""
  exit 1
else
  echo -e "${GREEN}${BOLD}  All resilience scenarios passed.${NC}"
  echo "  Full report: ${REPORT}"
  echo ""
  exit 0
fi
