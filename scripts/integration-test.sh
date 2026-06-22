#!/usr/bin/env bash
# M4 Full Integration Test — validates all advanced features together.
#
# Usage:
#   bash scripts/integration-test.sh            # full test suite
#   bash scripts/integration-test.sh --quick    # skip slow tests (no pod reschedule)
#   bash scripts/integration-test.sh --section 17  # run only #17 tests
#
# Output:
#   Console: colour PASS/FAIL per test
#   File:    integration-test-report.txt (append)
set -euo pipefail

# ── Colours & helpers ─────────────────────────────────────────────────────────
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'
BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'
PASS=0; FAIL=0; SKIP=0
FAILS=()
REPORT_FILE="integration-test-report.txt"
QUICK=false
SECTION_FILTER=""

for arg in "$@"; do
  case "$arg" in
    --quick)     QUICK=true ;;
    --section)   shift; SECTION_FILTER="$1" ;;
  esac
done

pass()  { echo -e "  ${GREEN}✔${NC} $*"; PASS=$((PASS+1));  echo "PASS  $*" >> "${REPORT_FILE}"; }
fail()  { echo -e "  ${RED}✘${NC} $*"; FAIL=$((FAIL+1));    echo "FAIL  $*" >> "${REPORT_FILE}"; FAILS+=("$*"); }
skip()  { echo -e "  ${YELLOW}–${NC} $* (skipped)"; SKIP=$((SKIP+1)); echo "SKIP  $*" >> "${REPORT_FILE}"; }
title() { echo -e "\n${BOLD}${BLUE}══ $* ══${NC}"; echo "" >> "${REPORT_FILE}"; echo "=== $* ===" >> "${REPORT_FILE}"; }
info()  { echo -e "    ${YELLOW}→${NC} $*"; }

run_section() {
  [[ -z "${SECTION_FILTER}" ]] || [[ "${SECTION_FILTER}" == "$1" ]]
}

{
echo "=========================================="
echo " University M4 Integration Test Report"
echo " $(date)"
echo "=========================================="
} > "${REPORT_FILE}"

echo ""
echo -e "${BOLD}${BLUE}  University M4 Integration Test  ${NC}"
echo -e "${BOLD}${BLUE}  $(date)${NC}"
echo ""

# ── 0. Prerequisites ──────────────────────────────────────────────────────────
title "Prerequisites"

if kubectl cluster-info >/dev/null 2>&1; then
  pass "kubectl can reach the cluster"
  CLUSTER=$(kubectl config current-context 2>/dev/null || echo "unknown")
  info "Context: ${CLUSTER}"
else
  echo -e "${RED}[FATAL]${NC} kubectl cannot reach any cluster. Aborting."
  exit 1
fi

for tool in kubectl helm curl jq; do
  if command -v "${tool}" &>/dev/null; then
    pass "${tool} is installed"
  else
    fail "${tool} is not installed (some tests may fail)"
  fi
done

for NS in library student-portal moodle; do
  if kubectl get namespace "${NS}" >/dev/null 2>&1; then
    pass "Namespace ${NS} exists"
  else
    fail "Namespace ${NS} does not exist — deploy apps first"
  fi
done

# ── #17: Ingress, TLS, NetworkPolicy ─────────────────────────────────────────
if run_section 17; then
title "#17 – Ingress, TLS, NetworkPolicies"

# cert-manager
if kubectl get namespace cert-manager >/dev/null 2>&1; then
  pass "cert-manager namespace exists"
  CERTMGR_PODS=$(kubectl get pods -n cert-manager --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
  if [[ "${CERTMGR_PODS}" -ge 3 ]]; then
    pass "cert-manager pods running (${CERTMGR_PODS} pods)"
  else
    fail "cert-manager pods not all running (${CERTMGR_PODS} running, expected ≥3)"
  fi
else
  fail "cert-manager namespace missing — run: bash scripts/setup-m4.sh"
fi

# ClusterIssuers
for ISSUER in selfsigned-bootstrap university-ca-issuer; do
  if kubectl get clusterissuer "${ISSUER}" >/dev/null 2>&1; then
    READY=$(kubectl get clusterissuer "${ISSUER}" -o jsonpath='{.status.conditions[0].status}' 2>/dev/null)
    if [[ "${READY}" == "True" ]]; then
      pass "ClusterIssuer ${ISSUER} is Ready"
    else
      fail "ClusterIssuer ${ISSUER} exists but not Ready (status: ${READY:-unknown})"
    fi
  else
    fail "ClusterIssuer ${ISSUER} not found"
  fi
done

# TLS certificates
declare -A CERT_NS=([library-tls]=library [student-portal-tls]=student-portal [moodle-tls]=moodle)
for CERT in library-tls student-portal-tls moodle-tls; do
  NS="${CERT_NS[$CERT]}"
  if kubectl get certificate "${CERT}" -n "${NS}" >/dev/null 2>&1; then
    READY=$(kubectl get certificate "${CERT}" -n "${NS}" -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}' 2>/dev/null)
    if [[ "${READY}" == "True" ]]; then
      pass "Certificate ${CERT} (${NS}) is Ready"
    else
      fail "Certificate ${CERT} (${NS}) not Ready (status: ${READY:-pending})"
    fi
  else
    fail "Certificate ${CERT} not found in namespace ${NS}"
  fi
done

# TLS secrets issued
for SECRET_NS in library student-portal moodle; do
  SECRET="${SECRET_NS}-tls"
  [[ "${SECRET_NS}" == "student-portal" ]] && SECRET="student-portal-tls"
  if kubectl get secret "${SECRET}" -n "${SECRET_NS}" >/dev/null 2>&1; then
    pass "TLS Secret ${SECRET} exists in ${SECRET_NS}"
  else
    fail "TLS Secret ${SECRET} missing in ${SECRET_NS}"
  fi
done

# Nginx Ingress Controller
if kubectl get pods -n ingress-nginx --field-selector=status.phase=Running --no-headers 2>/dev/null | grep -q .; then
  pass "Nginx Ingress Controller pod is running"
elif kubectl get pods -A -l "app.kubernetes.io/name=ingress-nginx" --field-selector=status.phase=Running --no-headers 2>/dev/null | grep -q .; then
  pass "Nginx Ingress Controller pod is running (non-standard namespace)"
else
  fail "Nginx Ingress Controller pod not found or not running"
fi

# Ingress resources
declare -A INGRESS_NS=([library-ingress]=library [student-portal-ingress]=student-portal [moodle-ingress]=moodle)
for ING in library-ingress student-portal-ingress moodle-ingress; do
  NS="${INGRESS_NS[$ING]}"
  if kubectl get ingress "${ING}" -n "${NS}" >/dev/null 2>&1; then
    pass "Ingress ${ING} exists in ${NS}"
  else
    fail "Ingress ${ING} missing in ${NS}"
  fi
done

# NetworkPolicies — check default-deny exists
for NS in library student-portal moodle; do
  NP_COUNT=$(kubectl get networkpolicies -n "${NS}" --no-headers 2>/dev/null | wc -l)
  if [[ "${NP_COUNT}" -ge 3 ]]; then
    pass "NetworkPolicies in ${NS}: ${NP_COUNT} rules found"
  elif [[ "${NP_COUNT}" -ge 1 ]]; then
    fail "NetworkPolicies in ${NS}: only ${NP_COUNT} found (expected ≥3 — missing egress rules?)"
  else
    fail "No NetworkPolicies in ${NS}"
  fi
done

# Verify HTTPS reachability via curl (self-signed cert — use -k)
INGRESS_IP=$(kubectl get service -n ingress-nginx ingress-nginx-controller \
  -o jsonpath='{.status.loadBalancer.ingress[0].ip}' 2>/dev/null || \
  kubectl get service -A -l "app.kubernetes.io/component=controller" \
  -o jsonpath='{.items[0].status.loadBalancer.ingress[0].ip}' 2>/dev/null || echo "")

if [[ -z "${INGRESS_IP}" ]]; then
  INGRESS_IP=$(minikube ip 2>/dev/null || echo "")
fi

if [[ -n "${INGRESS_IP}" ]]; then
  for HOST in library.university.local portal.university.local moodle.university.local; do
    HTTP_CODE=$(curl -sk --resolve "${HOST}:443:${INGRESS_IP}" \
      "https://${HOST}/" -o /dev/null -w "%{http_code}" --connect-timeout 5 2>/dev/null || echo "000")
    if [[ "${HTTP_CODE}" =~ ^(200|301|302|307|308|401|403)$ ]]; then
      pass "HTTPS ${HOST} → HTTP ${HTTP_CODE}"
    else
      fail "HTTPS ${HOST} → HTTP ${HTTP_CODE} (expected 2xx/3xx)"
    fi
  done
else
  skip "Cannot determine Ingress IP — skipping HTTPS reachability tests"
fi

fi  # end section 17

# ── #18: RBAC, Pod Security Standards, Security Controls ─────────────────────
if run_section 18; then
title "#18 – RBAC, Pod Security Standards, Security Controls"

# PSS labels
for NS in library student-portal moodle; do
  ENFORCE=$(kubectl get namespace "${NS}" \
    -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/enforce}' 2>/dev/null || echo "")
  WARN=$(kubectl get namespace "${NS}" \
    -o jsonpath='{.metadata.labels.pod-security\.kubernetes\.io/warn}' 2>/dev/null || echo "")
  if [[ "${ENFORCE}" == "baseline" ]]; then
    pass "PSS enforce:baseline on namespace ${NS}"
  else
    fail "PSS enforce label missing or wrong on ${NS} (got: '${ENFORCE}')"
  fi
  if [[ "${WARN}" == "restricted" ]]; then
    pass "PSS warn:restricted on namespace ${NS}"
  else
    fail "PSS warn label missing or wrong on ${NS} (got: '${WARN}')"
  fi
done

# RBAC roles
for NS in library student-portal moodle; do
  for ROLE in app-operator app-viewer; do
    if kubectl get role "${ROLE}" -n "${NS}" >/dev/null 2>&1; then
      pass "Role ${ROLE} exists in ${NS}"
    else
      fail "Role ${ROLE} missing in ${NS}"
    fi
  done
  if kubectl get serviceaccount ci-deployer -n "${NS}" >/dev/null 2>&1; then
    pass "ServiceAccount ci-deployer exists in ${NS}"
  else
    fail "ServiceAccount ci-deployer missing in ${NS}"
  fi
done

# securityContext on running pods — spot check one pod per namespace
for NS in library student-portal moodle; do
  # Get any running pod in the namespace
  POD=$(kubectl get pod -n "${NS}" --field-selector=status.phase=Running \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
  if [[ -z "${POD}" ]]; then
    fail "No running pods in ${NS} — cannot check securityContext"
    continue
  fi

  # Check runAsNonRoot at pod spec level
  RUN_AS_NON_ROOT=$(kubectl get pod "${POD}" -n "${NS}" \
    -o jsonpath='{.spec.securityContext.runAsNonRoot}' 2>/dev/null || echo "")
  if [[ "${RUN_AS_NON_ROOT}" == "true" ]]; then
    pass "Pod ${POD} (${NS}): runAsNonRoot=true"
  else
    fail "Pod ${POD} (${NS}): runAsNonRoot not set (got: '${RUN_AS_NON_ROOT}')"
  fi

  # Check automountServiceAccountToken
  AUTO_MOUNT=$(kubectl get pod "${POD}" -n "${NS}" \
    -o jsonpath='{.spec.automountServiceAccountToken}' 2>/dev/null || echo "true")
  if [[ "${AUTO_MOUNT}" == "false" ]]; then
    pass "Pod ${POD} (${NS}): automountServiceAccountToken=false"
  else
    fail "Pod ${POD} (${NS}): automountServiceAccountToken not disabled (got: '${AUTO_MOUNT}')"
  fi

  # Check first container's allowPrivilegeEscalation
  APE=$(kubectl get pod "${POD}" -n "${NS}" \
    -o jsonpath='{.spec.containers[0].securityContext.allowPrivilegeEscalation}' 2>/dev/null || echo "")
  if [[ "${APE}" == "false" ]]; then
    pass "Pod ${POD} (${NS}): allowPrivilegeEscalation=false"
  else
    fail "Pod ${POD} (${NS}): allowPrivilegeEscalation not set (got: '${APE}')"
  fi
done

fi  # end section 18

# ── #19: Storage, StatefulSets, Backup ───────────────────────────────────────
if run_section 19; then
title "#19 – Storage, StatefulSets, Backup"

# StorageClass
if kubectl get storageclass university-data >/dev/null 2>&1; then
  RECLAIM=$(kubectl get storageclass university-data \
    -o jsonpath='{.reclaimPolicy}' 2>/dev/null)
  pass "StorageClass university-data exists (reclaimPolicy: ${RECLAIM})"
  if [[ "${RECLAIM}" == "Retain" ]]; then
    pass "StorageClass reclaimPolicy is Retain"
  else
    fail "StorageClass reclaimPolicy should be Retain (got: ${RECLAIM})"
  fi
else
  fail "StorageClass university-data not found — run: bash scripts/setup-storage.sh"
fi

# PVCs — Bound status
declare -A PVC_NS=(
  [library-db-pvc]=library
  [library-uploads-pvc]=library
  [student-portal-db-pvc]=student-portal
  [moodle-db-pvc]=moodle
  [moodle-data-pvc]=moodle
)
for PVC in "${!PVC_NS[@]}"; do
  NS="${PVC_NS[$PVC]}"
  STATUS=$(kubectl get pvc "${PVC}" -n "${NS}" \
    -o jsonpath='{.status.phase}' 2>/dev/null || echo "NotFound")
  if [[ "${STATUS}" == "Bound" ]]; then
    pass "PVC ${PVC} (${NS}) is Bound"
  elif [[ "${STATUS}" == "NotFound" ]]; then
    fail "PVC ${PVC} not found in ${NS}"
  else
    fail "PVC ${PVC} (${NS}) is ${STATUS} (expected Bound)"
  fi
done

# StatefulSets
declare -A STS_NS=([library-db]=library [student-portal-db]=student-portal [moodle-db]=moodle)
for STS in "${!STS_NS[@]}"; do
  NS="${STS_NS[$STS]}"
  READY=$(kubectl get statefulset "${STS}" -n "${NS}" \
    -o jsonpath='{.status.readyReplicas}' 2>/dev/null || echo "0")
  if [[ "${READY:-0}" -ge 1 ]]; then
    pass "StatefulSet ${STS} (${NS}): ${READY} ready replica(s)"
  else
    fail "StatefulSet ${STS} (${NS}): 0 ready replicas"
  fi
done

# Backup PVCs
declare -A BACKUP_PVC_NS=(
  [library-backup-pvc]=library
  [student-portal-backup-pvc]=student-portal
  [moodle-backup-pvc]=moodle
)
for PVC in "${!BACKUP_PVC_NS[@]}"; do
  NS="${BACKUP_PVC_NS[$PVC]}"
  STATUS=$(kubectl get pvc "${PVC}" -n "${NS}" \
    -o jsonpath='{.status.phase}' 2>/dev/null || echo "NotFound")
  if [[ "${STATUS}" == "Bound" ]]; then
    pass "Backup PVC ${PVC} (${NS}) is Bound"
  elif [[ "${STATUS}" == "NotFound" ]]; then
    fail "Backup PVC ${PVC} not found in ${NS} — run: bash scripts/setup-storage.sh"
  else
    fail "Backup PVC ${PVC} (${NS}) is ${STATUS}"
  fi
done

# CronJobs exist
declare -A CJ_NS=(
  [library-db-backup]=library
  [student-portal-db-backup]=student-portal
  [moodle-db-backup]=moodle
  [moodle-data-backup]=moodle
)
for CJ in "${!CJ_NS[@]}"; do
  NS="${CJ_NS[$CJ]}"
  if kubectl get cronjob "${CJ}" -n "${NS}" >/dev/null 2>&1; then
    SCHED=$(kubectl get cronjob "${CJ}" -n "${NS}" -o jsonpath='{.spec.schedule}' 2>/dev/null)
    pass "CronJob ${CJ} (${NS}) scheduled: ${SCHED}"
  else
    fail "CronJob ${CJ} missing in ${NS}"
  fi
done

# Data persistence test (skip in --quick mode)
if ${QUICK}; then
  skip "Data persistence pod-reschedule test (--quick mode)"
else
  info "Running data persistence test on library-db..."
  LIB_DB_POD=$(kubectl get pod -n library -l "app=library,component=db" \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

  if [[ -z "${LIB_DB_POD}" ]]; then
    fail "Data persistence: library-db pod not found"
  else
    # Write test row
    MARKER="persist_test_$(date +%s)"
    if kubectl exec "${LIB_DB_POD}" -n library -- \
      psql -U lib_user -d library_db -c \
      "CREATE TABLE IF NOT EXISTS _integration_test (marker TEXT); INSERT INTO _integration_test VALUES ('${MARKER}');" \
      >/dev/null 2>&1; then
      pass "Data persistence: test row inserted (marker: ${MARKER})"

      # Delete pod (StatefulSet recreates it)
      info "Deleting ${LIB_DB_POD} — StatefulSet will recreate it..."
      kubectl delete pod "${LIB_DB_POD}" -n library >/dev/null 2>&1
      kubectl wait pod/library-db-0 -n library \
        --for=condition=Ready --timeout=90s >/dev/null 2>&1

      # Verify row persists
      FOUND=$(kubectl exec library-db-0 -n library -- \
        psql -U lib_user -d library_db -tAc \
        "SELECT COUNT(*) FROM _integration_test WHERE marker='${MARKER}';" 2>/dev/null || echo "0")
      if [[ "${FOUND:-0}" -ge 1 ]]; then
        pass "Data persistence: row survived pod reschedule"
        # Cleanup
        kubectl exec library-db-0 -n library -- \
          psql -U lib_user -d library_db -c \
          "DELETE FROM _integration_test WHERE marker='${MARKER}';" >/dev/null 2>&1 || true
      else
        fail "Data persistence: test row NOT found after pod reschedule — data loss!"
      fi
    else
      fail "Data persistence: cannot write to library-db (pod may be not ready or app schema not initialized)"
    fi
  fi
fi

# On-demand backup test (run a manual backup job)
if ${QUICK}; then
  skip "On-demand backup smoke test (--quick mode)"
else
  info "Triggering a manual library backup job..."
  JOB_NAME="library-db-backup-integration-$(date +%s)"
  if kubectl create job "${JOB_NAME}" \
    --from=cronjob/library-db-backup -n library >/dev/null 2>&1; then
    if kubectl wait job/"${JOB_NAME}" -n library \
      --for=condition=complete --timeout=120s >/dev/null 2>&1; then
      pass "On-demand backup job ${JOB_NAME} completed successfully"
    else
      fail "On-demand backup job ${JOB_NAME} did not complete in 120s"
    fi
    kubectl delete job "${JOB_NAME}" -n library >/dev/null 2>&1 || true
  else
    fail "Could not create backup job from CronJob library-db-backup"
  fi
fi

fi  # end section 19

# ── #20: Monitoring & Logging ─────────────────────────────────────────────────
if run_section 20; then
title "#20 – Monitoring & Logging"

# monitoring namespace
if kubectl get namespace monitoring >/dev/null 2>&1; then
  pass "Namespace monitoring exists"
else
  fail "Namespace monitoring missing — run: bash scripts/setup-monitoring.sh"
fi

# Prometheus
PROM_READY=$(kubectl get pods -n monitoring -l "app.kubernetes.io/name=prometheus" \
  --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
if [[ "${PROM_READY}" -ge 1 ]]; then
  pass "Prometheus pod running"
else
  fail "Prometheus pod not running in monitoring namespace"
fi

# Grafana
GRAF_READY=$(kubectl get pods -n monitoring -l "app.kubernetes.io/name=grafana" \
  --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
if [[ "${GRAF_READY}" -ge 1 ]]; then
  pass "Grafana pod running"
else
  fail "Grafana pod not running in monitoring namespace"
fi

# Alertmanager
AM_READY=$(kubectl get pods -n monitoring -l "app.kubernetes.io/name=alertmanager" \
  --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
if [[ "${AM_READY}" -ge 1 ]]; then
  pass "Alertmanager pod running"
else
  fail "Alertmanager pod not running in monitoring namespace"
fi

# Loki
LOKI_READY=$(kubectl get pods -n monitoring -l "app=loki" \
  --field-selector=status.phase=Running --no-headers 2>/dev/null | wc -l)
if [[ "${LOKI_READY}" -ge 1 ]]; then
  pass "Loki pod running"
else
  fail "Loki pod not running — run: bash scripts/setup-monitoring.sh"
fi

# Promtail DaemonSet
if kubectl get daemonset -n monitoring -l "app=promtail" >/dev/null 2>&1 || \
   kubectl get daemonset promtail -n monitoring >/dev/null 2>&1; then
  PT_DESIRED=$(kubectl get daemonset -n monitoring \
    -o jsonpath='{.items[?(@.metadata.name=="promtail")].status.desiredNumberScheduled}' 2>/dev/null || echo "0")
  PT_READY=$(kubectl get daemonset -n monitoring \
    -o jsonpath='{.items[?(@.metadata.name=="promtail")].status.numberReady}' 2>/dev/null || echo "0")
  if [[ "${PT_READY:-0}" -ge 1 ]]; then
    pass "Promtail DaemonSet: ${PT_READY}/${PT_DESIRED} pods ready"
  else
    fail "Promtail DaemonSet: 0/${PT_DESIRED} pods ready"
  fi
else
  fail "Promtail DaemonSet not found in monitoring namespace"
fi

# PrometheusRule for university alerts
if kubectl get prometheusrule university-app-alerts -n monitoring >/dev/null 2>&1; then
  RULE_COUNT=$(kubectl get prometheusrule university-app-alerts -n monitoring \
    -o jsonpath='{.spec.groups}' 2>/dev/null | jq 'length' 2>/dev/null || echo "0")
  pass "PrometheusRule university-app-alerts: ${RULE_COUNT} rule groups"
else
  fail "PrometheusRule university-app-alerts not found in monitoring"
fi

# Grafana dashboards ConfigMaps
for CM in university-overview-dashboard university-logs-dashboard; do
  if kubectl get configmap "${CM}" -n monitoring >/dev/null 2>&1; then
    pass "Grafana dashboard ConfigMap ${CM} exists"
  else
    fail "Grafana dashboard ConfigMap ${CM} missing"
  fi
done

# Prometheus API health check (via kubectl port-forward in background)
if ! ${QUICK}; then
  info "Checking Prometheus API health..."
  kubectl port-forward svc/kube-prometheus-stack-prometheus 19090:9090 \
    -n monitoring >/dev/null 2>&1 &
  PF_PID=$!
  sleep 3

  HTTP_CODE=$(curl -s http://localhost:19090/-/healthy \
    -o /dev/null -w "%{http_code}" --connect-timeout 5 2>/dev/null || echo "000")
  kill "${PF_PID}" 2>/dev/null || true

  if [[ "${HTTP_CODE}" == "200" ]]; then
    pass "Prometheus API /healthy → 200 OK"
  else
    fail "Prometheus API /healthy → ${HTTP_CODE} (expected 200)"
  fi

  info "Checking Loki API health..."
  kubectl port-forward svc/loki-stack 13100:3100 \
    -n monitoring >/dev/null 2>&1 &
  PF_PID=$!
  sleep 3

  HTTP_CODE=$(curl -s http://localhost:13100/ready \
    -o /dev/null -w "%{http_code}" --connect-timeout 5 2>/dev/null || echo "000")
  kill "${PF_PID}" 2>/dev/null || true

  if [[ "${HTTP_CODE}" == "200" ]]; then
    pass "Loki API /ready → 200 OK"
  else
    fail "Loki API /ready → ${HTTP_CODE} (expected 200)"
  fi
fi

fi  # end section 20

# ── Cross-component integration ───────────────────────────────────────────────
if run_section cross || [[ -z "${SECTION_FILTER}" ]]; then
title "Cross-Component Integration"

# All 3 app frontends are reachable from within the cluster
for NS_APP in "library:library-frontend-svc" "student-portal:student-portal-frontend-svc" "moodle:moodle-svc"; do
  NS="${NS_APP%%:*}"
  SVC="${NS_APP##*:}"
  PORT=80
  [[ "${SVC}" == "moodle-svc" ]] && PORT=8080

  HTTP_CODE=$(kubectl run curl-test-"${NS//-/}" \
    --image=curlimages/curl:latest \
    --restart=Never \
    --rm \
    --attach \
    -n "${NS}" \
    --quiet \
    -- curl -s "http://${SVC}:${PORT}/" \
       -o /dev/null -w "%{http_code}" --connect-timeout 5 2>/dev/null || echo "000")

  if [[ "${HTTP_CODE}" =~ ^(200|301|302|307|308)$ ]]; then
    pass "In-cluster: ${NS}/${SVC} → HTTP ${HTTP_CODE}"
  else
    fail "In-cluster: ${NS}/${SVC} → HTTP ${HTTP_CODE} (expected 2xx/3xx)"
  fi
done

# Backend health endpoints
declare -A BACKEND_SVC=([library]=library-backend-svc [student-portal]=student-portal-backend-svc)
declare -A BACKEND_PATH=([library]=/health [student-portal]=/health/)
for NS in library student-portal; do
  SVC="${BACKEND_SVC[$NS]}"
  PATH_="${BACKEND_PATH[$NS]}"
  HTTP_CODE=$(kubectl run curl-backend-"${NS//-/}" \
    --image=curlimages/curl:latest \
    --restart=Never \
    --rm \
    --attach \
    -n "${NS}" \
    --quiet \
    -- curl -s "http://${SVC}:5000${PATH_}" \
       -o /dev/null -w "%{http_code}" --connect-timeout 5 2>/dev/null || echo "000")
  if [[ "${HTTP_CODE}" == "200" ]]; then
    pass "Backend health: ${NS}/${SVC}${PATH_} → 200 OK"
  else
    fail "Backend health: ${NS}/${SVC}${PATH_} → ${HTTP_CODE} (expected 200)"
  fi
done

# Prometheus scrapes app namespace targets
if kubectl get namespace monitoring >/dev/null 2>&1; then
  info "Querying Prometheus for app namespace metrics..."
  kubectl port-forward svc/kube-prometheus-stack-prometheus 19091:9090 \
    -n monitoring >/dev/null 2>&1 &
  PF_PID=$!
  sleep 3

  TARGETS=$(curl -s 'http://localhost:19091/api/v1/targets?state=active' 2>/dev/null | \
    jq -r '.data.activeTargets[].labels.namespace' 2>/dev/null | \
    sort -u | grep -E "library|student-portal|moodle" | wc -l || echo "0")
  kill "${PF_PID}" 2>/dev/null || true

  if [[ "${TARGETS:-0}" -ge 1 ]]; then
    pass "Prometheus scrapes app namespaces (${TARGETS} namespace target(s) active)"
  else
    fail "Prometheus has no active targets in app namespaces (library/student-portal/moodle)"
  fi
fi

# Loki receives logs from app namespaces
if kubectl get pods -n monitoring -l "app=loki" --field-selector=status.phase=Running \
  --no-headers 2>/dev/null | grep -q .; then
  kubectl port-forward svc/loki-stack 13101:3100 \
    -n monitoring >/dev/null 2>&1 &
  PF_PID=$!
  sleep 3

  LOKI_RESULT=$(curl -s \
    'http://localhost:13101/loki/api/v1/query?query={namespace="library"}&limit=1' \
    2>/dev/null | jq -r '.status' 2>/dev/null || echo "error")
  kill "${PF_PID}" 2>/dev/null || true

  if [[ "${LOKI_RESULT}" == "success" ]]; then
    pass "Loki is queryable and returns results for namespace=library"
  else
    fail "Loki query failed or returned no results (status: ${LOKI_RESULT})"
  fi
fi

fi  # end cross-component

# ── Final report ──────────────────────────────────────────────────────────────
echo ""
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo -e "${BOLD}  Integration Test Results${NC}"
echo -e "${BOLD}══════════════════════════════════════════════════════${NC}"
echo ""
echo -e "  ${GREEN}✔ PASSED:${NC}  ${PASS}"
echo -e "  ${RED}✘ FAILED:${NC}  ${FAIL}"
echo -e "  ${YELLOW}– SKIPPED:${NC} ${SKIP}"
TOTAL=$((PASS + FAIL + SKIP))
echo ""
echo "  Total:    ${TOTAL}"
echo ""

{
echo ""
echo "══ Summary ══"
echo "PASSED:  ${PASS}"
echo "FAILED:  ${FAIL}"
echo "SKIPPED: ${SKIP}"
echo "TOTAL:   ${TOTAL}"
} >> "${REPORT_FILE}"

if [[ "${FAIL}" -gt 0 ]]; then
  echo -e "${RED}${BOLD}  Defects to fix:${NC}"
  for F in "${FAILS[@]}"; do
    echo -e "  ${RED}✘${NC} ${F}"
    echo "  ✘ ${F}" >> "${REPORT_FILE}"
  done
  echo ""
  echo "  Full report: ${REPORT_FILE}"
  echo ""
  exit 1
else
  echo -e "${GREEN}${BOLD}  All tests passed.${NC}"
  echo ""
  echo "  Full report: ${REPORT_FILE}"
  echo ""
  exit 0
fi
