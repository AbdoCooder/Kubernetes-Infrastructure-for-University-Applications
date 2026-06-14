#!/usr/bin/env bash
# Builds all application Docker images and optionally pushes them to a registry.
# Supports three targets:
#   local   – builds into Minikube's Docker daemon (no push needed, cluster can pull directly)
#   registry– builds and pushes to REGISTRY (Docker Hub or any OCI registry)
#   both    – builds locally AND pushes to registry
#
# Usage:
#   ./scripts/build-push-images.sh [TARGET] [VERSION]
#
# Examples:
#   ./scripts/build-push-images.sh local 1.0.0
#   ./scripts/build-push-images.sh registry 1.0.0
#   ./scripts/build-push-images.sh both 1.1.0
#
# Environment variables (override defaults):
#   REGISTRY   – image registry prefix  (default: docker.io/universityproject)
#   VERSION    – image tag              (default: 1.0.0)
#   CLUSTER    – minikube profile name  (default: university-cluster)

set -euo pipefail

TARGET="${1:-local}"
VERSION="${2:-1.0.0}"
REGISTRY="${REGISTRY:-docker.io/universityproject}"
CLUSTER="${CLUSTER:-university-cluster}"
SRC_ROOT="src"                     # root of application source code
DOCKERFILES="dockerfiles"

# ── Colours ───────────────────────────────────────────────────────────────────
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; CYAN='\033[0;36m'
BOLD='\033[1m'; NC='\033[0m'
info()    { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()    { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }
section() { echo -e "\n${CYAN}${BOLD}── $* ──${NC}"; }

# ── Image catalogue ───────────────────────────────────────────────────────────
# Format: "image-name:dockerfile-dir:build-context-relative-to-src"
declare -a IMAGES=(
  "student-portal-frontend:${DOCKERFILES}/student-portal/frontend:${SRC_ROOT}/student-portal/frontend"
  "student-portal-backend:${DOCKERFILES}/student-portal/backend:${SRC_ROOT}/student-portal/backend"
  "library-frontend:${DOCKERFILES}/library/frontend:${SRC_ROOT}/library/frontend"
  "library-backend:${DOCKERFILES}/library/backend:${SRC_ROOT}/library/backend"
  "moodle:${DOCKERFILES}/moodle:${DOCKERFILES}/moodle"
)

PASS=0; FAIL=0
declare -A BUILD_RESULTS

# ── Helpers ───────────────────────────────────────────────────────────────────
check_docker() {
  command -v docker &>/dev/null || error "Docker is not installed."
  docker info &>/dev/null        || error "Docker daemon is not running."
}

check_minikube() {
  command -v minikube &>/dev/null || error "minikube is not installed. Run scripts/cluster-setup.sh first."
  STATUS=$(minikube status -p "$CLUSTER" --format='{{.Host}}' 2>/dev/null || echo "NotFound")
  [ "$STATUS" = "Running" ] || error "Cluster '${CLUSTER}' is not running."
}

use_minikube_docker() {
  info "Pointing Docker CLI at Minikube's daemon..."
  eval "$(minikube docker-env -p "$CLUSTER")"
}

restore_docker() {
  eval "$(minikube docker-env -p "$CLUSTER" --unset)" 2>/dev/null || true
}

check_context() {
  # Warn if build context directory does not exist
  local CTX="$1" NAME="$2"
  if [ ! -d "$CTX" ]; then
    warn "Build context '${CTX}' for '${NAME}' does not exist yet."
    warn "Create the application source under '${CTX}' before building."
    return 1
  fi
  return 0
}

copy_nginx_conf() {
  # nginx.conf lives alongside the Dockerfile but is needed in the build context
  local APP="$1" CTX="$2"
  local NGINX_SRC="${DOCKERFILES}/${APP}/nginx.conf"
  if [ -f "$NGINX_SRC" ] && [ -d "$CTX" ]; then
    cp "$NGINX_SRC" "${CTX}/nginx.conf"
  fi
}

build_image() {
  local NAME="$1" DOCKERFILE_DIR="$2" CTX="$3"
  local FULL_TAG="${REGISTRY}/${NAME}:${VERSION}"
  local LATEST_TAG="${REGISTRY}/${NAME}:latest"

  info "Building ${BOLD}${NAME}:${VERSION}${NC}"
  info "  Dockerfile : ${DOCKERFILE_DIR}/Dockerfile"
  info "  Context    : ${CTX}"
  info "  Tag        : ${FULL_TAG}"

  if ! check_context "$CTX" "$NAME"; then
    warn "Skipping ${NAME} — source code not found."
    BUILD_RESULTS[$NAME]="SKIPPED"
    return
  fi

  # Copy supporting config files into context (nginx.conf, php.ini, etc.)
  local APP
  APP=$(echo "$DOCKERFILE_DIR" | awk -F'/' '{print $2}')
  [ -f "${DOCKERFILE_DIR}/nginx.conf" ]       && cp "${DOCKERFILE_DIR}/nginx.conf"       "${CTX}/nginx.conf"
  [ -f "${DOCKERFILE_DIR}/php.ini" ]          && cp "${DOCKERFILE_DIR}/php.ini"           "${CTX}/php.ini"
  [ -f "${DOCKERFILE_DIR}/moodle-apache.conf" ] && cp "${DOCKERFILE_DIR}/moodle-apache.conf" "${CTX}/moodle-apache.conf"

  if docker build \
       -f "${DOCKERFILE_DIR}/Dockerfile" \
       -t "${FULL_TAG}" \
       -t "${LATEST_TAG}" \
       --label "version=${VERSION}" \
       --label "built-by=university-team" \
       --label "build-date=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
       "$CTX"; then
    info "  ${GREEN}✔${NC} Build succeeded: ${FULL_TAG}"
    BUILD_RESULTS[$NAME]="BUILT"
    ((PASS++))
  else
    error "  Build failed for ${NAME}."
    BUILD_RESULTS[$NAME]="FAILED"
    ((FAIL++))
  fi
}

push_image() {
  local NAME="$1"
  local FULL_TAG="${REGISTRY}/${NAME}:${VERSION}"
  local LATEST_TAG="${REGISTRY}/${NAME}:latest"

  if [ "${BUILD_RESULTS[$NAME]:-}" != "BUILT" ]; then
    warn "Skipping push for ${NAME} (not built)."
    return
  fi

  info "Pushing ${FULL_TAG}..."
  docker push "${FULL_TAG}"
  docker push "${LATEST_TAG}"
  info "  ${GREEN}✔${NC} Pushed: ${FULL_TAG}"
  BUILD_RESULTS[$NAME]="PUSHED"
}

print_summary() {
  section "Summary"
  echo ""
  printf "  %-35s  %s\n" "IMAGE" "STATUS"
  printf "  %-35s  %s\n" "─────────────────────────────────" "──────────"
  for entry in "${IMAGES[@]}"; do
    NAME="${entry%%:*}"
    ST="${BUILD_RESULTS[$NAME]:-UNKNOWN}"
    case "$ST" in
      BUILT|PUSHED) COL="$GREEN" ;;
      SKIPPED)      COL="$YELLOW" ;;
      *)            COL="$RED" ;;
    esac
    printf "  %-35s  ${COL}%s${NC}\n" "${REGISTRY}/${NAME}:${VERSION}" "$ST"
  done
  echo ""
  echo "  Built: ${PASS}  |  Failed: ${FAIL}"
  echo ""
  if [ "$TARGET" = "local" ] || [ "$TARGET" = "both" ]; then
    echo "  Images are available inside Minikube's Docker daemon."
    echo "  In your Helm values, set imagePullPolicy: Never for local images."
  fi
  echo ""
}

# ── Main ──────────────────────────────────────────────────────────────────────
main() {
  echo -e "${CYAN}${BOLD}=== Build & Push Images ===${NC}"
  echo -e "  Target  : ${TARGET}"
  echo -e "  Registry: ${REGISTRY}"
  echo -e "  Version : ${VERSION}"
  echo ""

  check_docker

  case "$TARGET" in
    local)
      check_minikube
      use_minikube_docker
      for entry in "${IMAGES[@]}"; do
        IFS=':' read -r NAME DOCKERFILE_DIR CTX <<< "$entry"
        build_image "$NAME" "$DOCKERFILE_DIR" "$CTX"
      done
      restore_docker
      ;;
    registry)
      for entry in "${IMAGES[@]}"; do
        IFS=':' read -r NAME DOCKERFILE_DIR CTX <<< "$entry"
        build_image "$NAME" "$DOCKERFILE_DIR" "$CTX"
        push_image  "$NAME"
      done
      ;;
    both)
      check_minikube
      use_minikube_docker
      for entry in "${IMAGES[@]}"; do
        IFS=':' read -r NAME DOCKERFILE_DIR CTX <<< "$entry"
        build_image "$NAME" "$DOCKERFILE_DIR" "$CTX"
      done
      restore_docker
      for entry in "${IMAGES[@]}"; do
        NAME="${entry%%:*}"
        push_image "$NAME"
      done
      ;;
    *)
      error "Unknown target '${TARGET}'. Use: local | registry | both"
      ;;
  esac

  print_summary
}

main "$@"
