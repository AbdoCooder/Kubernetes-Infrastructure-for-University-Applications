#!/usr/bin/env bash
# Enforces and audits ResourceQuota + LimitRange for all three application namespaces.
#
# Steps:
#   apply   – render ResourceQuota/LimitRange from Helm chart values and apply
#   audit   – show quota usage per namespace and warn when utilisation > 80%
#   pods    – show each pod's declared requests and limits
#   all     – run apply → audit → pods (default)
#
# Usage:
#   ./scripts/rancher-quota-enforce.sh [apply|audit|pods|all]

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHARTS_DIR="${REPO_ROOT}/helm-charts"

WARN_THRESHOLD=80   # percent utilisation that triggers a warning

APPS=(student-portal moodle library)
declare -A NAMESPACES=([student-portal]=student-portal [moodle]=moodle [library]=library)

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

# Convert human-readable Kubernetes quantities to milliCPU or MiB for comparison.
# cpu_to_milli "500m" → 500 ; cpu_to_milli "1" → 1000
cpu_to_milli() {
  local val="$1"
  if [[ "${val}" =~ ^([0-9]+)m$ ]]; then
    echo "${BASH_REMATCH[1]}"
  elif [[ "${val}" =~ ^([0-9]+)$ ]]; then
    echo $(( BASH_REMATCH[1] * 1000 ))
  else
    echo 0
  fi
}

# mem_to_mib "256Mi" → 256 ; mem_to_mib "1Gi" → 1024 ; mem_to_mib "1500Mi" → 1500
mem_to_mib() {
  local val="$1"
  if [[ "${val}" =~ ^([0-9]+)Mi$ ]]; then
    echo "${BASH_REMATCH[1]}"
  elif [[ "${val}" =~ ^([0-9]+)Gi$ ]]; then
    echo $(( BASH_REMATCH[1] * 1024 ))
  elif [[ "${val}" =~ ^([0-9]+)$ ]]; then
    echo $(( BASH_REMATCH[1] / 1048576 ))
  else
    echo 0
  fi
}

# ─── step: apply ──────────────────────────────────────────────────────────────
step_apply() {
  require helm kubectl

  echo ""
  echo "─── Applying ResourceQuota + LimitRange ─────────────────────────────────"

  for app in "${APPS[@]}"; do
    ns="${NAMESPACES[$app]}"
    chart="${CHARTS_DIR}/${app}"

    if ! kubectl get namespace "${ns}" &>/dev/null; then
      warn "Namespace '${ns}' does not exist — creating it"
      kubectl create namespace "${ns}"
    fi

    log "Rendering and applying quotas for ${app} (namespace: ${ns})…"

    helm template "${app}" "${chart}" \
      --namespace "${ns}" \
      --show-only templates/resourcequota.yaml \
      2>/dev/null | kubectl apply -f -

    ok "${app}: ResourceQuota + LimitRange applied"
  done
}

# ─── step: audit ──────────────────────────────────────────────────────────────
step_audit() {
  require kubectl

  local overall_warn=0

  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  printf "  %-20s  %-12s  %-12s  %-10s  %s\n" "NAMESPACE" "RESOURCE" "USED" "HARD" "UTIL%"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

  for ns in "${APPS[@]}"; do
    quota_json=$(kubectl get resourcequota -n "${ns}" -o json 2>/dev/null || echo '{"items":[]}')
    quota_count=$(echo "${quota_json}" | python3 -c "import sys,json; print(len(json.load(sys.stdin)['items']))" 2>/dev/null || echo 0)

    if [[ "${quota_count}" -eq 0 ]]; then
      printf "  %-20s  %-40s\n" "${ns}" "(no ResourceQuota found — run 'apply' step)"
      continue
    fi

    # Parse quota via python3 (guaranteed available; jq may not be)
    echo "${quota_json}" | python3 - <<PYEOF
import sys, json

data = json.load(sys.stdin)
ns = "${ns}"
warn_threshold = ${WARN_THRESHOLD}
has_warning = False

for quota in data["items"]:
    hard = quota["status"].get("hard", {})
    used = quota["status"].get("used", {})

    for key in sorted(hard.keys()):
        h_raw = hard[key]
        u_raw = used.get(key, "0")

        # normalise for display
        h_disp = h_raw
        u_disp = u_raw

        # calculate utilisation percent where possible
        util = ""
        try:
            if key in ("requests.cpu", "limits.cpu"):
                def cpu_m(v):
                    if v.endswith("m"): return int(v[:-1])
                    return int(v) * 1000
                h_v, u_v = cpu_m(h_raw), cpu_m(u_raw)
                pct = int(u_v * 100 / h_v) if h_v else 0
                util = f"{pct}%"
                if pct >= warn_threshold:
                    util += " ⚠"
                    has_warning = True
            elif key in ("requests.memory", "limits.memory"):
                def mem_mib(v):
                    if v.endswith("Gi"): return int(v[:-2]) * 1024
                    if v.endswith("Mi"): return int(v[:-2])
                    if v.endswith("Ki"): return int(v[:-2]) // 1024
                    return int(v) // 1048576
                h_v, u_v = mem_mib(h_raw), mem_mib(u_raw)
                pct = int(u_v * 100 / h_v) if h_v else 0
                util = f"{pct}%"
                if pct >= warn_threshold:
                    util += " ⚠"
                    has_warning = True
            elif key in ("pods", "persistentvolumeclaims"):
                h_v, u_v = int(h_raw), int(u_raw)
                pct = int(u_v * 100 / h_v) if h_v else 0
                util = f"{pct}%"
                if pct >= warn_threshold:
                    util += " ⚠"
                    has_warning = True
        except Exception:
            pass

        print(f"  {ns:<20}  {key:<28}  {u_disp:<12}  {h_disp:<10}  {util}")

PYEOF
    echo ""
  done

  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  echo "  ⚠  = utilisation ≥ ${WARN_THRESHOLD}% — consider raising the quota"
  echo ""
}

# ─── step: pods ───────────────────────────────────────────────────────────────
step_pods() {
  require kubectl

  echo ""
  echo "─── Pod resource declarations ───────────────────────────────────────────"

  for ns in "${APPS[@]}"; do
    echo ""
    echo "  Namespace: ${ns}"

    pod_json=$(kubectl get pods -n "${ns}" -o json 2>/dev/null || echo '{"items":[]}')
    echo "${pod_json}" | python3 - <<PYEOF
import sys, json

data = json.load(sys.stdin)
ns = "${ns}"

if not data["items"]:
    print("    (no pods running)")
else:
    print(f"  {'POD':<40} {'CONTAINER':<20} {'CPU-REQ':>8} {'CPU-LIM':>8} {'MEM-REQ':>9} {'MEM-LIM':>9}")
    print("  " + "─" * 100)
    for pod in data["items"]:
        pname = pod["metadata"]["name"]
        phase = pod["status"].get("phase", "Unknown")
        for c in pod["spec"]["containers"]:
            res = c.get("resources", {})
            req = res.get("requests", {})
            lim = res.get("limits", {})
            cname = c["name"]
            cpu_req = req.get("cpu", "—")
            cpu_lim = lim.get("cpu", "—")
            mem_req = req.get("memory", "—")
            mem_lim = lim.get("memory", "—")
            print(f"  {pname:<40} {cname:<20} {cpu_req:>8} {cpu_lim:>8} {mem_req:>9} {mem_lim:>9}")

PYEOF
  done

  echo ""

  # Live usage (requires metrics-server)
  echo "─── Live pod resource usage (requires metrics-server) ───────────────────"
  for ns in "${APPS[@]}"; do
    echo ""
    echo "  Namespace: ${ns}"
    kubectl top pods -n "${ns}" 2>/dev/null | sed 's/^/  /' || \
      echo "  (metrics-server not available — run: minikube addons enable metrics-server)"
  done
  echo ""
}

# ─── step: limitranges ────────────────────────────────────────────────────────
step_limitranges() {
  require kubectl
  echo ""
  echo "─── LimitRange configuration ────────────────────────────────────────────"
  for ns in "${APPS[@]}"; do
    echo ""
    echo "  Namespace: ${ns}"
    kubectl describe limitrange -n "${ns}" 2>/dev/null | sed 's/^/  /' || \
      echo "  (no LimitRange found)"
  done
  echo ""
}

# ─── main ─────────────────────────────────────────────────────────────────────
STEP="${1:-all}"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "  Rancher Quota Enforce — step: ${STEP}"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

case "${STEP}" in
  apply)       step_apply ;;
  audit)       step_audit ;;
  pods)        step_pods ;;
  limitranges) step_limitranges ;;
  all)
    step_apply
    step_audit
    step_pods
    step_limitranges
    ;;
  *) fail "Unknown step: ${STEP}. Use apply|audit|pods|limitranges|all" ;;
esac
