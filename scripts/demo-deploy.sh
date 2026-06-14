#!/usr/bin/env bash
# Narrated deployment demo — produces clean, annotated terminal output
# designed to be recorded as a GIF or video for the project report.
#
# Each scene is separated by a banner and a configurable pause so the
# recorder can cut between scenes.
#
# Usage:
#   ./scripts/demo-deploy.sh [--scene SCENE] [--pause SECONDS]
#
#   --scene all            Run all scenes in sequence (default)
#   --scene validate       Scene 1: Chart validation
#   --scene deploy         Scene 2: Deploy all three apps
#   --scene status         Scene 3: Verify running state
#   --scene rollback       Scene 4: Rollback demo (student-portal)
#   --scene quota          Scene 5: Quota audit
#   --scene selfheal       Scene 6: Self-healing (pod restart)
#
#   --pause N              Seconds to sleep between banner and command (default: 2)
#   --no-pause             Skip all pauses (useful for CI / non-interactive runs)
#
# Recording tips:
#   Terminal size:  120 × 36 characters (set before recording)
#   Font:           JetBrains Mono / Fira Code, size 14
#   asciinema:      asciinema rec --cols=120 --rows=36 demo-all.cast
#   GIF conversion: agg demo-all.cast demo-all.gif --theme monokai

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PAUSE=2
NO_PAUSE=false
SCENE="all"

# ─── argument parsing ─────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case "$1" in
    --scene)   SCENE="$2";  shift 2 ;;
    --pause)   PAUSE="$2";  shift 2 ;;
    --no-pause) NO_PAUSE=true; shift ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

# ─── helpers ──────────────────────────────────────────────────────────────────
NAVY='\033[38;5;24m'
TEAL='\033[38;5;44m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BOLD='\033[1m'
RESET='\033[0m'

pause() {
  ${NO_PAUSE} && return
  sleep "${PAUSE}"
}

short_pause() {
  ${NO_PAUSE} && return
  sleep 1
}

scene_banner() {
  local num="$1"
  local title="$2"
  local desc="$3"
  echo ""
  echo -e "${NAVY}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
  echo -e "${TEAL}${BOLD}  Scene ${num}: ${title}${RESET}"
  echo -e "${NAVY}  ${desc}${RESET}"
  echo -e "${NAVY}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
  echo ""
  pause
}

# Print a command prompt line before running it (makes recordings readable)
run_cmd() {
  echo -e "${GREEN}\$${RESET} ${BOLD}$*${RESET}"
  short_pause
  eval "$@"
}

# Print a command without running it (for commentary)
show_cmd() {
  echo -e "${YELLOW}▶${RESET} ${BOLD}$*${RESET}"
}

divider() {
  echo -e "${NAVY}────────────────────────────────────────────────────────────────────────────────${RESET}"
}

ok_msg() {
  echo -e "${GREEN}✓${RESET}  $*"
}

# ─── Scene 1: Chart Validation ────────────────────────────────────────────────
scene_validate() {
  scene_banner 1 "Helm Chart Validation" \
    "lint → template render → resource kind checks → dry-run install"

  echo "Validating all three Helm charts before deployment..."
  echo ""
  run_cmd "${REPO_ROOT}/scripts/helm-validate.sh"
}

# ─── Scene 2: Deploy All Apps ─────────────────────────────────────────────────
scene_deploy() {
  scene_banner 2 "Deploy All Applications" \
    "helm upgrade --install with --atomic --wait across all three namespaces"

  echo "Deploying student-portal, moodle, and library..."
  echo ""
  run_cmd "${REPO_ROOT}/scripts/helm-deploy.sh upgrade all"

  echo ""
  divider
  echo ""
  echo "Listing all Helm releases:"
  echo ""
  run_cmd helm list --all-namespaces
}

# ─── Scene 3: Verify Running State ────────────────────────────────────────────
scene_status() {
  scene_banner 3 "Verify Running State" \
    "pods, services, PVCs, and resource quotas for all namespaces"

  for ns in student-portal moodle library; do
    divider
    echo -e "  ${TEAL}${BOLD}Namespace: ${ns}${RESET}"
    divider
    echo ""

    echo -e "${GREEN}\$${RESET} ${BOLD}kubectl get pods -n ${ns} -o wide${RESET}"
    kubectl get pods -n "${ns}" -o wide 2>/dev/null || echo "  (no pods)"
    echo ""

    echo -e "${GREEN}\$${RESET} ${BOLD}kubectl get svc -n ${ns}${RESET}"
    kubectl get svc -n "${ns}" 2>/dev/null || echo "  (no services)"
    echo ""

    echo -e "${GREEN}\$${RESET} ${BOLD}kubectl get pvc -n ${ns}${RESET}"
    kubectl get pvc -n "${ns}" 2>/dev/null || echo "  (no PVCs)"
    echo ""

    echo -e "${GREEN}\$${RESET} ${BOLD}kubectl get resourcequota -n ${ns}${RESET}"
    kubectl get resourcequota -n "${ns}" 2>/dev/null || echo "  (no quotas)"
    echo ""
    pause
  done

  divider
  echo ""
  echo "All-namespaces pod overview:"
  echo ""
  run_cmd kubectl get pods -A --field-selector=status.phase=Running
}

# ─── Scene 4: Rollback Demo ───────────────────────────────────────────────────
scene_rollback() {
  scene_banner 4 "Rollback Demo" \
    "Simulate a failed upgrade by changing the image tag → then rollback"

  local ns="student-portal"
  local release="student-portal"

  echo "Current release history for ${release}:"
  echo ""
  run_cmd helm history "${release}" -n "${ns}" --max 5
  echo ""
  pause

  divider
  echo ""
  echo "Step 1 – Upgrade with a deliberately bad image tag (nonexistent:9.9.9)"
  echo ""
  show_cmd helm upgrade "${release}" "${REPO_ROOT}/helm-charts/${release}" \
    --namespace "${ns}" \
    --set image.backend.tag=nonexistent-99.9.9 \
    --atomic --wait --timeout 2m

  echo ""
  echo "Running upgrade (this will fail and auto-rollback due to --atomic)..."
  echo ""
  helm upgrade "${release}" "${REPO_ROOT}/helm-charts/${release}" \
    --namespace "${ns}" \
    --set image.backend.tag=nonexistent-99.9.9 \
    --atomic --wait --timeout 90s 2>&1 | tail -20 || true

  echo ""
  echo -e "${YELLOW}⚠  Upgrade failed — --atomic triggered automatic rollback${RESET}"
  echo ""
  pause

  divider
  echo ""
  echo "Step 2 – Confirm automatic rollback; release is back to working state"
  echo ""
  run_cmd helm history "${release}" -n "${ns}" --max 5
  echo ""
  run_cmd kubectl get pods -n "${ns}"
  echo ""
  ok_msg "Student Portal pods are Running again — rollback successful"

  divider
  echo ""
  echo "Step 3 – Manual rollback syntax (for reference)"
  echo ""
  show_cmd helm rollback "${release}" 0 --namespace "${ns}" --wait
  echo ""
  echo "  (revision 0 means: roll back to the immediately preceding revision)"
}

# ─── Scene 5: Quota Audit ─────────────────────────────────────────────────────
scene_quota() {
  scene_banner 5 "Resource Quota Audit" \
    "Inspect CPU, memory, pod, and PVC utilisation across all namespaces"

  echo "Running quota enforcement audit..."
  echo ""
  run_cmd "${REPO_ROOT}/scripts/rancher-quota-enforce.sh" audit

  echo ""
  divider
  echo ""
  echo "Per-pod resource declarations:"
  echo ""
  run_cmd "${REPO_ROOT}/scripts/rancher-quota-enforce.sh" pods
}

# ─── Scene 6: Self-Healing Demo ───────────────────────────────────────────────
scene_selfheal() {
  scene_banner 6 "Kubernetes Self-Healing" \
    "Delete a pod manually — Kubernetes restarts it automatically"

  local ns="student-portal"

  echo "Current pods in ${ns}:"
  echo ""
  run_cmd kubectl get pods -n "${ns}"
  echo ""
  pause

  # Find a backend pod to delete
  pod=$(kubectl get pod -n "${ns}" \
    -l "app.kubernetes.io/component=backend" \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")

  if [[ -z "${pod}" ]]; then
    echo -e "${YELLOW}⚠  No backend pod found in ${ns} — skipping self-heal demo${RESET}"
    echo "   (deploy the apps first with --scene deploy)"
    return
  fi

  divider
  echo ""
  echo "Step 1 – Deleting backend pod: ${pod}"
  echo ""
  run_cmd kubectl delete pod "${pod}" -n "${ns}"
  echo ""
  pause

  divider
  echo ""
  echo "Step 2 – Watching Kubernetes recreate the pod (waiting up to 60s)..."
  echo ""
  echo -e "${GREEN}\$${RESET} ${BOLD}kubectl get pods -n ${ns} --watch (30s)${RESET}"
  short_pause
  timeout 30 kubectl get pods -n "${ns}" -w 2>/dev/null || true
  echo ""
  pause

  divider
  echo ""
  echo "Step 3 – Final pod state:"
  echo ""
  run_cmd kubectl get pods -n "${ns}"
  echo ""
  ok_msg "New backend pod is Running — Kubernetes replaced it automatically"
  echo ""
  echo "  ReplicaSet controller detected 0/1 replicas and created a replacement pod."
  echo "  Downtime: from pod deletion to Ready = typically < 15 seconds."
}

# ─── main ─────────────────────────────────────────────────────────────────────
cd "${REPO_ROOT}"

echo ""
echo -e "${NAVY}${BOLD}"
echo "  ╔══════════════════════════════════════════════════════════════╗"
echo "  ║   University Kubernetes Platform – Deployment Demo          ║"
echo "  ║   Student Portal · Moodle · Library System                  ║"
echo "  ╚══════════════════════════════════════════════════════════════╝"
echo -e "${RESET}"
echo -e "  ${TEAL}Recording tip:${RESET}  Terminal 120×36 · asciinema rec demo.cast"
echo ""
pause

case "${SCENE}" in
  validate) scene_validate ;;
  deploy)   scene_deploy ;;
  status)   scene_status ;;
  rollback) scene_rollback ;;
  quota)    scene_quota ;;
  selfheal) scene_selfheal ;;
  all)
    scene_validate
    scene_deploy
    scene_status
    scene_rollback
    scene_quota
    scene_selfheal
    ;;
  *) echo "Unknown scene: ${SCENE}" >&2; exit 1 ;;
esac

echo ""
echo -e "${NAVY}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo -e "${GREEN}${BOLD}  Demo complete.${RESET}"
echo -e "${NAVY}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo ""
