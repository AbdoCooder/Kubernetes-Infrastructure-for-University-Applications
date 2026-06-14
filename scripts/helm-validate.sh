#!/usr/bin/env bash
# Validates all three Helm charts: lint → template render → dry-run install.
# Usage:
#   ./scripts/helm-validate.sh [app]
#   app: student-portal | moodle | library | all (default: all)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHARTS_DIR="${REPO_ROOT}/helm-charts"

TARGET="${1:-all}"

PASS=0
FAIL=0

# ─── helpers ──────────────────────────────────────────────────────────────────
log()     { echo "[$(date '+%H:%M:%S')] $*"; }
pass()    { echo "  [PASS] $*"; ((PASS++)); }
fail_check() { echo "  [FAIL] $*" >&2; ((FAIL++)); }

require_helm() {
  command -v helm &>/dev/null || { echo "helm not found — install it first" >&2; exit 1; }
}

# ─── per-chart validation ─────────────────────────────────────────────────────
validate_chart() {
  local release="$1"
  local chart="${CHARTS_DIR}/${release}"
  local ns="${release}"

  echo ""
  echo "┌─ ${release} ─────────────────────────────────────────"

  # 1. Chart directory exists
  if [[ -d "${chart}" ]]; then
    pass "Chart directory exists: ${chart}"
  else
    fail_check "Chart directory not found: ${chart}"
    return
  fi

  # 2. Required files present
  for f in Chart.yaml values.yaml templates/_helpers.tpl; do
    if [[ -f "${chart}/${f}" ]]; then
      pass "File present: ${f}"
    else
      fail_check "Missing: ${chart}/${f}"
    fi
  done

  # 3. helm lint
  log "Running helm lint…"
  if helm lint "${chart}" --strict 2>&1 | grep -q "0 chart(s) failed"; then
    pass "helm lint passed (strict mode)"
  else
    lint_out=$(helm lint "${chart}" --strict 2>&1 || true)
    if echo "${lint_out}" | grep -q "\[ERROR\]"; then
      fail_check "helm lint errors:\n${lint_out}"
    else
      pass "helm lint passed (warnings only)"
    fi
  fi

  # 4. helm template (dry render, no cluster needed)
  log "Running helm template…"
  if helm template "${release}" "${chart}" \
      --namespace "${ns}" \
      --debug 2>/dev/null | grep -q "^apiVersion:"; then
    template_count=$(helm template "${release}" "${chart}" --namespace "${ns}" 2>/dev/null \
      | grep -c "^apiVersion:" || true)
    pass "helm template rendered ${template_count} resource(s)"
  else
    fail_check "helm template produced no output or failed"
  fi

  # 5. Template renders key resource kinds
  rendered=$(helm template "${release}" "${chart}" --namespace "${ns}" 2>/dev/null)
  for kind in Deployment Service ConfigMap Secret PersistentVolumeClaim; do
    if echo "${rendered}" | grep -q "^kind: ${kind}"; then
      pass "Kind present: ${kind}"
    else
      fail_check "Kind missing: ${kind}"
    fi
  done

  # NetworkPolicy (if enabled in values)
  np_enabled=$(helm template "${release}" "${chart}" --namespace "${ns}" 2>/dev/null \
    | grep -c "^kind: NetworkPolicy" || true)
  if [[ "${np_enabled}" -gt 0 ]]; then
    pass "NetworkPolicy present (${np_enabled} policies)"
  else
    log "  [INFO] NetworkPolicy not rendered (networkPolicy.enabled=false or not present)"
  fi

  # 6. helm install --dry-run (requires cluster access; skip gracefully if unavailable)
  log "Running helm install --dry-run…"
  if kubectl cluster-info &>/dev/null 2>&1; then
    if helm upgrade --install "${release}" "${chart}" \
        --namespace "${ns}" \
        --create-namespace \
        --dry-run 2>&1 | grep -q "manifest_sorter"; then
      pass "helm install --dry-run succeeded"
    else
      # helm dry-run output varies — just check exit code
      if helm upgrade --install "${release}" "${chart}" \
          --namespace "${ns}" \
          --create-namespace \
          --dry-run &>/dev/null; then
        pass "helm install --dry-run succeeded"
      else
        fail_check "helm install --dry-run failed"
      fi
    fi
  else
    log "  [SKIP] No cluster reachable — skipping dry-run install"
  fi

  echo "└──────────────────────────────────────────────────────"
}

# ─── main ─────────────────────────────────────────────────────────────────────
require_helm

APPS=()
if [[ "${TARGET}" == "all" ]]; then
  APPS=(student-portal moodle library)
else
  case "${TARGET}" in
    student-portal|moodle|library) APPS=("${TARGET}") ;;
    *) echo "Unknown app '${TARGET}'. Use student-portal|moodle|library|all" >&2; exit 1 ;;
  esac
fi

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Helm Chart Validation"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

for app in "${APPS[@]}"; do
  validate_chart "${app}"
done

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
printf "  Results:  PASS=%d  FAIL=%d\n" "${PASS}" "${FAIL}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

[[ "${FAIL}" -eq 0 ]] || exit 1
