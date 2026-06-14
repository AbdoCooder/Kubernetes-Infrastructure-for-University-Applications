#!/usr/bin/env bash
# Checks all test pods in the team-test namespace and prints a readiness
# table for the whole team. Run after each member has run test-deployment.sh.
#
# Usage:
#   ./scripts/verify-all-deployments.sh

set -euo pipefail

NAMESPACE="team-test"
MEMBERS=("abdo" "ridha" "member3")

# ── Colours ───────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
section() { echo -e "\n${CYAN}${BOLD}── $* ──${NC}"; }

pass_count=0
fail_count=0
skip_count=0

# ── Cluster reachability ──────────────────────────────────────────────────────
if ! kubectl cluster-info &>/dev/null; then
  echo -e "${RED}[ERROR]${NC} Cannot reach cluster. Check kubeconfig."
  exit 1
fi

echo -e "${CYAN}${BOLD}=== Team Deployment Verification ===${NC}"
echo -e "  Namespace : ${NAMESPACE}"
echo -e "  Date      : $(date '+%Y-%m-%d %H:%M:%S')"

# ── Per-member checks ─────────────────────────────────────────────────────────
section "Individual deployment status"

declare -A STATUS_MAP
declare -A NODE_MAP
declare -A RESTART_MAP
declare -A LOG_MAP

for MEMBER in "${MEMBERS[@]}"; do
  DEPLOY_NAME="test-pod-${MEMBER}"
  echo ""
  echo -e "  ${BOLD}▸ ${MEMBER}${NC}"

  # Deployment exists?
  if ! kubectl get deployment "$DEPLOY_NAME" -n "$NAMESPACE" &>/dev/null; then
    echo -e "    ${YELLOW}⚠${NC}  Deployment not found — member has not run test-deployment.sh yet."
    STATUS_MAP[$MEMBER]="NOT_DEPLOYED"
    ((skip_count++))
    continue
  fi

  # Pod status
  POD_NAME=$(kubectl get pods -n "$NAMESPACE" \
    -l "app=test-pod,member=${MEMBER}" \
    --no-headers -o custom-columns=':metadata.name' 2>/dev/null | head -1)

  if [ -z "$POD_NAME" ]; then
    echo -e "    ${RED}✖${NC}  No pod found."
    STATUS_MAP[$MEMBER]="NO_POD"
    ((fail_count++))
    continue
  fi

  PHASE=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
    -o jsonpath='{.status.phase}' 2>/dev/null || echo "Unknown")
  READY=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
    --no-headers -o custom-columns=':status.containerStatuses[0].ready' 2>/dev/null || echo "false")
  NODE=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
    -o jsonpath='{.spec.nodeName}' 2>/dev/null || echo "unknown")
  RESTARTS=$(kubectl get pod "$POD_NAME" -n "$NAMESPACE" \
    -o jsonpath='{.status.containerStatuses[0].restartCount}' 2>/dev/null || echo "?")

  NODE_MAP[$MEMBER]="$NODE"
  RESTART_MAP[$MEMBER]="$RESTARTS"

  # Logs — last 5 lines and error check
  LOGS=$(kubectl logs "$POD_NAME" -n "$NAMESPACE" --tail=5 2>/dev/null || echo "")
  LOG_ERRORS=$(echo "$LOGS" | grep -ciE 'error|fatal|panic|crash' || echo "0")
  LOG_MAP[$MEMBER]="${LOG_ERRORS} error(s)"

  if [ "$PHASE" = "Running" ] && [ "$READY" = "true" ]; then
    echo -e "    ${GREEN}✔${NC}  Pod: ${POD_NAME}"
    echo -e "    ${GREEN}✔${NC}  Phase: ${PHASE}  |  Ready: ${READY}  |  Restarts: ${RESTARTS}"
    echo -e "    ${GREEN}✔${NC}  Node: ${NODE}"
    [ "$LOG_ERRORS" -gt 0 ] && \
      echo -e "    ${YELLOW}⚠${NC}  Log errors detected: ${LOG_ERRORS}" || \
      echo -e "    ${GREEN}✔${NC}  Logs: no errors"
    STATUS_MAP[$MEMBER]="PASS"
    ((pass_count++))
  else
    echo -e "    ${RED}✖${NC}  Pod: ${POD_NAME}"
    echo -e "    ${RED}✖${NC}  Phase: ${PHASE}  |  Ready: ${READY}  |  Restarts: ${RESTARTS}"
    STATUS_MAP[$MEMBER]="FAIL"
    ((fail_count++))
    # Show pod events for diagnosis
    echo ""
    echo -e "    ${YELLOW}Events:${NC}"
    kubectl describe pod "$POD_NAME" -n "$NAMESPACE" 2>/dev/null \
      | awk '/^Events:/,0' | tail -n +2 | head -8 | sed 's/^/    /'
  fi
done

# ── Log snippet per member ────────────────────────────────────────────────────
section "Recent logs"
for MEMBER in "${MEMBERS[@]}"; do
  POD_NAME=$(kubectl get pods -n "$NAMESPACE" \
    -l "app=test-pod,member=${MEMBER}" \
    --no-headers -o custom-columns=':metadata.name' 2>/dev/null | head -1)
  [ -z "$POD_NAME" ] && continue
  echo ""
  echo -e "  ${BOLD}${MEMBER}${NC} (${POD_NAME}):"
  kubectl logs "$POD_NAME" -n "$NAMESPACE" --tail=5 2>/dev/null \
    | sed 's/^/    /' || echo "    (no logs)"
done

# ── Summary table ─────────────────────────────────────────────────────────────
section "Summary"
echo ""
printf "  %-12s  %-14s  %-28s  %-10s  %s\n" \
  "MEMBER" "STATUS" "NODE" "RESTARTS" "LOG ERRORS"
printf "  %-12s  %-14s  %-28s  %-10s  %s\n" \
  "──────────" "──────────────" "──────────────────────────" "────────" "──────────"

for MEMBER in "${MEMBERS[@]}"; do
  ST="${STATUS_MAP[$MEMBER]:-NOT_DEPLOYED}"
  ND="${NODE_MAP[$MEMBER]:-—}"
  RS="${RESTART_MAP[$MEMBER]:-—}"
  LG="${LOG_MAP[$MEMBER]:-—}"
  case "$ST" in
    PASS)         COL="$GREEN" ;;
    NOT_DEPLOYED) COL="$YELLOW" ;;
    *)            COL="$RED" ;;
  esac
  printf "  %-12s  ${COL}%-14s${NC}  %-28s  %-10s  %s\n" \
    "$MEMBER" "$ST" "$ND" "$RS" "$LG"
done

# ── Final verdict ─────────────────────────────────────────────────────────────
echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
TOTAL=${#MEMBERS[@]}
if [ "$pass_count" -eq "$TOTAL" ]; then
  echo -e "${GREEN}${BOLD}  RESULT: ALL ${TOTAL}/${TOTAL} MEMBERS READY  ✔${NC}"
  echo "  Team deployment readiness confirmed."
  echo "  Update docs/deployment-readiness.md sign-off section."
elif [ "$pass_count" -gt 0 ]; then
  echo -e "${YELLOW}${BOLD}  RESULT: ${pass_count}/${TOTAL} MEMBERS READY  ⚠${NC}"
  echo "  ${skip_count} not yet deployed · ${fail_count} failed."
  echo "  Record blockers in docs/deployment-readiness.md."
else
  echo -e "${RED}${BOLD}  RESULT: 0/${TOTAL} MEMBERS READY  ✖${NC}"
  echo "  No members have successfully deployed yet."
fi
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
