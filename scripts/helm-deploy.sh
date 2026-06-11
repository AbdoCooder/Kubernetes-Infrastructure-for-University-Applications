#!/usr/bin/env bash
# Installs or upgrades all three university Helm charts.
# Usage:
#   ./scripts/helm-deploy.sh [install|upgrade|rollback|uninstall] [app]
#
#   app: student-portal | moodle | library | all (default: all)
#   action: install | upgrade | rollback | uninstall (default: upgrade)
#
# Examples:
#   ./scripts/helm-deploy.sh                          # upgrade --install all
#   ./scripts/helm-deploy.sh upgrade library          # upgrade library only
#   ./scripts/helm-deploy.sh rollback student-portal  # rollback to previous revision
#   ./scripts/helm-deploy.sh uninstall moodle

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHARTS_DIR="${REPO_ROOT}/helm-charts"

ACTION="${1:-upgrade}"
TARGET="${2:-all}"

# ─── namespace mapping ────────────────────────────────────────────────────────
declare -A NAMESPACES=(
  [student-portal]=student-portal
  [moodle]=moodle
  [library]=library
)

# ─── helpers ──────────────────────────────────────────────────────────────────
log()  { echo "[$(date '+%H:%M:%S')] $*"; }
ok()   { echo "[$(date '+%H:%M:%S')] ✓ $*"; }
fail() { echo "[$(date '+%H:%M:%S')] ✗ $*" >&2; exit 1; }

require_helm() {
  command -v helm &>/dev/null || fail "helm not found — install it first"
}

ensure_namespace() {
  local ns="$1"
  if ! kubectl get namespace "${ns}" &>/dev/null; then
    log "Creating namespace ${ns}"
    kubectl create namespace "${ns}"
  fi
}

# ─── per-chart actions ────────────────────────────────────────────────────────
helm_install_upgrade() {
  local release="$1"
  local chart="${CHARTS_DIR}/${release}"
  local ns="${NAMESPACES[$release]}"

  ensure_namespace "${ns}"

  log "Linting ${release}…"
  helm lint "${chart}" --quiet

  log "Deploying ${release} → namespace ${ns}"
  helm upgrade --install "${release}" "${chart}" \
    --namespace "${ns}" \
    --atomic \
    --timeout 5m \
    --wait

  ok "${release} deployed (revision $(helm list -n "${ns}" -q -f "^${release}$" | xargs helm history -n "${ns}" --max 1 2>/dev/null | tail -1 | awk '{print $1}' || echo '?'))"
}

helm_rollback() {
  local release="$1"
  local ns="${NAMESPACES[$release]}"

  log "Rolling back ${release} in namespace ${ns}"
  helm rollback "${release}" 0 --namespace "${ns}" --wait --timeout 5m
  ok "${release} rolled back"
}

helm_uninstall() {
  local release="$1"
  local ns="${NAMESPACES[$release]}"

  log "Uninstalling ${release} from namespace ${ns}"
  helm uninstall "${release}" --namespace "${ns}" || true
  ok "${release} uninstalled"
}

dispatch() {
  local release="$1"
  case "${ACTION}" in
    install|upgrade) helm_install_upgrade "${release}" ;;
    rollback)        helm_rollback        "${release}" ;;
    uninstall)       helm_uninstall       "${release}" ;;
    *) fail "Unknown action '${ACTION}'. Use install|upgrade|rollback|uninstall" ;;
  esac
}

# ─── main ─────────────────────────────────────────────────────────────────────
require_helm

APPS=()
if [[ "${TARGET}" == "all" ]]; then
  APPS=(student-portal moodle library)
else
  [[ -v NAMESPACES[$TARGET] ]] || fail "Unknown app '${TARGET}'. Use student-portal|moodle|library|all"
  APPS=("${TARGET}")
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Helm Deploy — action: ${ACTION}  target: ${TARGET}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

for app in "${APPS[@]}"; do
  dispatch "${app}"
done

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Summary"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
for app in "${APPS[@]}"; do
  ns="${NAMESPACES[$app]}"
  status=$(helm status "${app}" -n "${ns}" -o json 2>/dev/null | python3 -c "import sys,json; d=json.load(sys.stdin); print(d['info']['status'])" 2>/dev/null || echo "n/a")
  printf "  %-20s  namespace=%-18s  status=%s\n" "${app}" "${ns}" "${status}"
done
echo ""
