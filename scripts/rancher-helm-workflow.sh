#!/usr/bin/env bash
# Operationalizes the Rancher Apps/Marketplace Helm workflow.
#
# Steps executed (in order):
#   package   – helm package all three charts into /tmp/university-chart-repo/
#   serve     – start a local HTTP chart server on port 8080 (background)
#   register  – apply the Rancher ClusterRepo CR so the charts appear in
#               Apps & Marketplace inside the Rancher UI
#   deploy    – install / upgrade all three charts via helm-deploy.sh
#   validate  – confirm releases are tracked by Helm and visible via Rancher API
#   stop      – stop the local chart server started by 'serve'
#
# Usage:
#   ./scripts/rancher-helm-workflow.sh [--step STEP]
#
#   --step all      Run all steps in sequence (default)
#   --step package  Package charts only
#   --step serve    Start chart server only
#   --step register Apply ClusterRepo CR only
#   --step deploy   Deploy charts only
#   --step validate Validate only
#   --step stop     Stop the chart server
#
# Environment variables (optional):
#   RANCHER_URL     Default: https://rancher.university.local
#   RANCHER_TOKEN   Bearer token for Rancher API calls.
#                   Create one in Rancher UI: ☰ → API Keys → Add Key
#   CHART_PORT      Port for the local chart server. Default: 8080
#   REPO_DIR        Directory for packaged charts. Default: /tmp/university-chart-repo

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHARTS_DIR="${REPO_ROOT}/helm-charts"
GOVERNANCE_DIR="${REPO_ROOT}/manifests/rancher-governance"

RANCHER_URL="${RANCHER_URL:-https://rancher.university.local}"
RANCHER_TOKEN="${RANCHER_TOKEN:-}"
CHART_PORT="${CHART_PORT:-8080}"
REPO_DIR="${REPO_DIR:-/tmp/university-chart-repo}"
SERVER_PID_FILE="/tmp/university-chart-server.pid"

# ─── helpers ──────────────────────────────────────────────────────────────────
log()  { echo "[$(date '+%H:%M:%S')] $*"; }
ok()   { echo "[$(date '+%H:%M:%S')] ✓  $*"; }
warn() { echo "[$(date '+%H:%M:%S')] ⚠  $*"; }
fail() { echo "[$(date '+%H:%M:%S')] ✗  $*" >&2; exit 1; }

require() {
  for cmd in "$@"; do
    command -v "${cmd}" &>/dev/null || fail "${cmd} not found — install it first"
  done
}

rancher_api() {
  local path="$1"
  if [[ -z "${RANCHER_TOKEN}" ]]; then
    warn "RANCHER_TOKEN is not set — skipping API call: ${RANCHER_URL}${path}"
    return 0
  fi
  curl -sk -H "Authorization: Bearer ${RANCHER_TOKEN}" "${RANCHER_URL}${path}"
}

# ─── step: package ────────────────────────────────────────────────────────────
step_package() {
  require helm
  log "Packaging charts into ${REPO_DIR}/"
  mkdir -p "${REPO_DIR}"

  for app in student-portal moodle library; do
    chart="${CHARTS_DIR}/${app}"
    [[ -d "${chart}" ]] || fail "Chart not found: ${chart}"
    helm lint "${chart}" --quiet
    helm package "${chart}" -d "${REPO_DIR}/"
    ok "Packaged: ${app}"
  done

  helm repo index "${REPO_DIR}/"
  ok "index.yaml generated in ${REPO_DIR}/"
  log "Packaged charts:"
  ls -lh "${REPO_DIR}"/*.tgz
}

# ─── step: serve ──────────────────────────────────────────────────────────────
step_serve() {
  require python3

  if [[ -f "${SERVER_PID_FILE}" ]]; then
    old_pid=$(cat "${SERVER_PID_FILE}")
    if kill -0 "${old_pid}" 2>/dev/null; then
      warn "Chart server already running (PID ${old_pid})"
      return 0
    fi
  fi

  [[ -f "${REPO_DIR}/index.yaml" ]] || fail "index.yaml missing — run --step package first"

  log "Starting Helm chart HTTP server on port ${CHART_PORT}…"
  python3 -m http.server "${CHART_PORT}" --directory "${REPO_DIR}" \
    > /tmp/university-chart-server.log 2>&1 &
  echo $! > "${SERVER_PID_FILE}"

  sleep 1
  pid=$(cat "${SERVER_PID_FILE}")
  kill -0 "${pid}" 2>/dev/null || fail "Server failed to start — check /tmp/university-chart-server.log"

  ok "Chart server running (PID ${pid})"
  log "  Local URL:  http://localhost:${CHART_PORT}"
  log "  Minikube URL: http://host.minikube.internal:${CHART_PORT}"
  log "  Log: /tmp/university-chart-server.log"
}

# ─── step: stop ───────────────────────────────────────────────────────────────
step_stop() {
  if [[ -f "${SERVER_PID_FILE}" ]]; then
    pid=$(cat "${SERVER_PID_FILE}")
    if kill -0 "${pid}" 2>/dev/null; then
      kill "${pid}"
      ok "Chart server stopped (PID ${pid})"
    else
      warn "Server not running (stale PID ${pid})"
    fi
    rm -f "${SERVER_PID_FILE}"
  else
    warn "No server PID file found at ${SERVER_PID_FILE}"
  fi
}

# ─── step: register ───────────────────────────────────────────────────────────
step_register() {
  require kubectl

  log "Checking for Rancher catalog CRD…"
  if ! kubectl get crd clusterrepos.catalog.cattle.io &>/dev/null; then
    warn "CRD 'clusterrepos.catalog.cattle.io' not found."
    warn "This CRD is installed by Rancher. Is Rancher running?"
    warn "Falling back: adding chart repo to local Helm client instead."
    helm repo add university-apps "http://localhost:${CHART_PORT}" --force-update
    helm repo update university-apps
    ok "Helm repo 'university-apps' added locally"
    log "  helm search repo university-apps"
    helm search repo university-apps
    return 0
  fi

  log "Applying Rancher ClusterRepo resource…"
  # Apply only the ClusterRepo object from the combined file
  kubectl apply -f - <<EOF
apiVersion: catalog.cattle.io/v1
kind: ClusterRepo
metadata:
  name: university-apps
  annotations:
    field.cattle.io/description: "University project Helm charts"
spec:
  url: http://host.minikube.internal:${CHART_PORT}
EOF

  log "Waiting for ClusterRepo to sync (up to 60s)…"
  timeout=60
  elapsed=0
  while [[ "${elapsed}" -lt "${timeout}" ]]; do
    condition=$(kubectl get clusterrepos.catalog.cattle.io university-apps \
      -o jsonpath='{.status.conditions[?(@.type=="Downloaded")].status}' 2>/dev/null || echo "")
    if [[ "${condition}" == "True" ]]; then
      ok "ClusterRepo synced"
      break
    fi
    sleep 3
    ((elapsed += 3))
  done

  if [[ "${elapsed}" -ge "${timeout}" ]]; then
    warn "ClusterRepo did not sync within ${timeout}s — check Rancher logs"
    kubectl describe clusterrepos.catalog.cattle.io university-apps || true
  fi

  log "Verifying via Rancher API…"
  result=$(rancher_api "/v1/catalog.cattle.io.clusterrepos/university-apps" 2>/dev/null || echo "{}")
  if echo "${result}" | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('metadata',{}).get('name',''))" 2>/dev/null | grep -q "university-apps"; then
    ok "ClusterRepo verified via Rancher API"
  else
    warn "Could not verify ClusterRepo via API (set RANCHER_TOKEN for full validation)"
  fi
}

# ─── step: deploy ─────────────────────────────────────────────────────────────
step_deploy() {
  [[ -x "${REPO_ROOT}/scripts/helm-deploy.sh" ]] || fail "helm-deploy.sh not found or not executable"
  log "Deploying all three charts…"
  "${REPO_ROOT}/scripts/helm-deploy.sh" upgrade all
}

# ─── step: validate ───────────────────────────────────────────────────────────
step_validate() {
  require kubectl

  echo ""
  echo "─── Helm release status ────────────────────────────────────────────────"
  helm list --all-namespaces 2>/dev/null || warn "helm not found or no releases"

  echo ""
  echo "─── Helm-managed secrets (release tracking) ────────────────────────────"
  for ns in student-portal moodle library; do
    echo ""
    echo "  Namespace: ${ns}"
    kubectl get secrets -n "${ns}" \
      -l "owner=helm" \
      -o custom-columns="RELEASE:.metadata.labels.name,CHART:.metadata.labels.chart,STATUS:.metadata.labels.status,REVISION:.metadata.labels.version" \
      2>/dev/null || echo "  (no Helm secrets found)"
  done

  echo ""
  echo "─── Workloads per namespace ─────────────────────────────────────────────"
  for ns in student-portal moodle library; do
    echo ""
    echo "  Namespace: ${ns}"
    kubectl get deployments,pods -n "${ns}" \
      -o custom-columns="KIND:.kind,NAME:.metadata.name,READY:.status.readyReplicas,STATUS:.status.conditions[-1].type" \
      2>/dev/null | sed 's/^/  /' || echo "  (no workloads)"
  done

  echo ""
  echo "─── Rancher API apps check ──────────────────────────────────────────────"
  for ns in student-portal moodle library; do
    result=$(rancher_api "/v1/catalog.cattle.io.apps/${ns}" 2>/dev/null || echo "{}")
    if echo "${result}" | python3 -c \
        "import sys,json; d=json.load(sys.stdin); items=d.get('data',[]); [print(f'  {i[\"metadata\"][\"name\"]} → {i[\"spec\"][\"chart\"][\"metadata\"][\"name\"]} {i[\"spec\"][\"chart\"][\"metadata\"].get(\"version\",\"\")}') for i in items]" \
        2>/dev/null; then
      :
    else
      warn "  ${ns}: set RANCHER_TOKEN to validate via Rancher API"
    fi
  done

  echo ""
  ok "Validation complete"

  echo ""
  echo "─── Rancher UI guide ───────────────────────────────────────────────────"
  echo "  1. Open ${RANCHER_URL}"
  echo "  2. Navigate to Apps → Charts"
  echo "     → Verify 'university-apps' repository is listed"
  echo "     → Verify student-portal, moodle, library charts appear"
  echo "  3. Navigate to Apps → Installed Apps"
  echo "     → Filter by namespace: student-portal / moodle / library"
  echo "     → Verify each release shows status = deployed"
  echo "  4. Navigate to Cluster → Projects/Namespaces"
  echo "     → Verify all three namespaces are in 'University Apps' project"
  echo "  5. Navigate to each namespace → Resource Quotas"
  echo "     → Verify ResourceQuota and LimitRange are listed"
}

# ─── main ─────────────────────────────────────────────────────────────────────
STEP="all"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --step) STEP="$2"; shift 2 ;;
    all|package|serve|register|deploy|validate|stop) STEP="$1"; shift ;;
    *) fail "Unknown argument: $1. Usage: $0 [--step all|package|serve|register|deploy|validate|stop]" ;;
  esac
done

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Rancher Helm Workflow — step: ${STEP}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

case "${STEP}" in
  package)  step_package ;;
  serve)    step_serve ;;
  register) step_register ;;
  deploy)   step_deploy ;;
  validate) step_validate ;;
  stop)     step_stop ;;
  all)
    step_package
    step_serve
    step_register
    step_deploy
    step_validate
    ;;
  *) fail "Unknown step: ${STEP}" ;;
esac
echo ""
