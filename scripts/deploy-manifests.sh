#!/usr/bin/env bash
# Applies all Kubernetes manifests for the university platform in the correct order.
# Order matters: namespace → secret/configmap → pvc → db → backend → frontend
#
# Usage:
#   ./scripts/deploy-manifests.sh [APP]
#
# Examples:
#   ./scripts/deploy-manifests.sh               # deploy all apps
#   ./scripts/deploy-manifests.sh student-portal
#   ./scripts/deploy-manifests.sh library
#   ./scripts/deploy-manifests.sh library

set -euo pipefail

TARGET="${1:-all}"
MANIFESTS="manifests"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'
BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }
section() { echo -e "\n${CYAN}${BOLD}── $* ──${NC}"; }

check_cluster() {
  /usr/local/bin/kubectl cluster-info &>/dev/null || error "Cannot reach cluster. Run scripts/cluster-setup.sh first."
}

apply_app() {
  local APP="$1"
  local DIR="${MANIFESTS}/${APP}"

  [ -d "$DIR" ] || error "Manifest directory '${DIR}' not found."

  section "Deploying ${APP}"

  # Apply in explicit order for correct dependency sequencing
  local FILES=(
    "namespace.yaml"
    "configmap.yaml"
    "secret.yaml"
    "pvc.yaml"
    "postgres.yaml"
    "mariadb.yaml"
    "app.yaml"
    "backend.yaml"
    "frontend.yaml"
  )

  for FILE in "${FILES[@]}"; do
    local PATH="${DIR}/${FILE}"
    if [ -f "$PATH" ]; then
      info "Applying ${APP}/${FILE}..."
      /usr/local/bin/kubectl apply -f "$PATH"
    fi
  done
}

wait_for_app() {
  local APP="$1"
  local NS="$APP"

  section "Waiting for ${APP} pods"

  # Wait for each deployment to roll out (timeout: 3 min per deployment)
  for DEPLOY in $(/usr/local/bin/kubectl get deployments -n "$NS" --no-headers \
                    -o custom-columns=':metadata.name' 2>/dev/null); do
    info "Waiting for deployment/${DEPLOY} in namespace ${NS}..."
    if /usr/local/bin/kubectl rollout status deployment/"$DEPLOY" -n "$NS" --timeout=180s; then
      info "  ${GREEN}✔${NC} ${DEPLOY} is ready."
    else
      warn "  ${YELLOW}⚠${NC} ${DEPLOY} did not become ready within 3 minutes."
      warn "  Check: /usr/local/bin/kubectl describe deployment/${DEPLOY} -n ${NS}"
    fi
  done
}

print_status() {
  local APP="$1"
  local NS="$APP"

  echo ""
  info "Pod status for ${APP}:"
  /usr/local/bin/kubectl get pods -n "$NS" -o wide 2>/dev/null || true
  echo ""
  info "Services for ${APP}:"
  /usr/local/bin/kubectl get services -n "$NS" 2>/dev/null || true
}

print_summary() {
  section "Deployment Summary"
  echo ""
  for APP in student-portal library; do
    echo -e "  ${BOLD}${APP}${NC}"
    /usr/local/bin/kubectl get pods -n "$APP" --no-headers 2>/dev/null \
      | awk '{printf "    %-45s %s\n", $1, $3}' || echo "    (not deployed)"
    echo ""
  done
  echo "  Run ./scripts/validate-endpoints.sh to verify all endpoints."
  echo ""
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
  echo -e "${CYAN}${BOLD}=== Deploy Manifests ===${NC}"
  echo -e "  Target : ${TARGET}"
  check_cluster

  case "$TARGET" in
    all)
      for APP in student-portal library; do
        apply_app  "$APP"
        wait_for_app "$APP"
        print_status "$APP"
      done
      ;;
    student-portal|library)
      apply_app    "$TARGET"
      wait_for_app "$TARGET"
      print_status "$TARGET"
      ;;
    *)
      error "Unknown target '${TARGET}'. Use: all | student-portal | library"
      ;;
  esac

  print_summary
}

main "$@"
