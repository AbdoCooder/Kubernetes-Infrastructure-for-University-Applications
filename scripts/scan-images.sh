#!/usr/bin/env bash
# Scan all university project Docker images for vulnerabilities using Trivy.
# Fails (exit 1) if any image has HIGH or CRITICAL severity vulnerabilities.
#
# Usage:
#   bash scripts/scan-images.sh                  # scan all images
#   bash scripts/scan-images.sh --fix-only        # show only fixable vulns
#   SEVERITY=CRITICAL bash scripts/scan-images.sh # only fail on CRITICAL
#
# Requires: trivy (https://aquasecurity.github.io/trivy/)
#   Install: curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin

set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; BLUE='\033[0;34m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
fail()  { echo -e "${RED}[FAIL]${NC}  $*"; }
title() { echo -e "\n${BLUE}══ $* ══${NC}"; }

DOCKERHUB_USER="${DOCKERHUB_USER:-abataoui}"
SEVERITY="${SEVERITY:-HIGH,CRITICAL}"
FIX_ONLY="${1:-}"
FAILED=0

IMAGES=(
  "${DOCKERHUB_USER}/library-backend:latest"
  "${DOCKERHUB_USER}/library-frontend:latest"
  "${DOCKERHUB_USER}/student-portal-backend:latest"
  "${DOCKERHUB_USER}/student-portal-frontend:latest"
  "${DOCKERHUB_USER}/moodle:latest"
)

# ── Verify trivy is installed ─────────────────────────────────────────────────
if ! command -v trivy &>/dev/null; then
  echo "trivy not found. Install it:"
  echo "  curl -sfL https://raw.githubusercontent.com/aquasecurity/trivy/main/contrib/install.sh | sh -s -- -b /usr/local/bin"
  exit 1
fi

TRIVY_VERSION=$(trivy --version 2>&1 | head -1)
info "Using ${TRIVY_VERSION}"
info "Severity filter: ${SEVERITY}"
echo ""

REPORT_DIR="trivy-reports"
mkdir -p "${REPORT_DIR}"

# ── Scan each image ───────────────────────────────────────────────────────────
for IMAGE in "${IMAGES[@]}"; do
  title "Scanning ${IMAGE}"

  SAFE_NAME=$(echo "${IMAGE}" | tr '/:' '--')
  REPORT_FILE="${REPORT_DIR}/${SAFE_NAME}.json"

  TRIVY_ARGS=(
    image
    --severity "${SEVERITY}"
    --format json
    --output "${REPORT_FILE}"
    --exit-code 1
  )

  if [[ "${FIX_ONLY}" == "--fix-only" ]]; then
    TRIVY_ARGS+=(--ignore-unfixed)
  fi

  TRIVY_ARGS+=("${IMAGE}")

  if trivy "${TRIVY_ARGS[@]}" 2>/dev/null; then
    info "${IMAGE} — PASSED (no ${SEVERITY} vulnerabilities)"
  else
    EXIT_CODE=$?
    if [[ ${EXIT_CODE} -eq 1 ]]; then
      fail "${IMAGE} — FAILED (${SEVERITY} vulnerabilities found)"
      FAILED=$((FAILED + 1))

      # Print a human-readable summary from the JSON report
      if command -v jq &>/dev/null && [[ -f "${REPORT_FILE}" ]]; then
        echo ""
        jq -r '
          .Results[]? |
          select(.Vulnerabilities != null) |
          .Target as $target |
          .Vulnerabilities[] |
          select(.Severity == "CRITICAL" or .Severity == "HIGH") |
          "  [\(.Severity)] \(.VulnerabilityID) in \(.PkgName) \(.InstalledVersion) → \(.FixedVersion // "no fix") | \(.Title // "")"
        ' "${REPORT_FILE}" | head -20
        echo ""
      fi
    fi
  fi
done

# ── Summary ───────────────────────────────────────────────────────────────────
echo ""
echo "════════════════════════════════════════════"
if [[ ${FAILED} -eq 0 ]]; then
  echo -e "${GREEN}  All images passed — no ${SEVERITY} vulnerabilities${NC}"
  echo "  Reports saved to: ${REPORT_DIR}/"
  exit 0
else
  echo -e "${RED}  ${FAILED}/${#IMAGES[@]} images have ${SEVERITY} vulnerabilities${NC}"
  echo "  Full reports: ${REPORT_DIR}/"
  echo ""
  echo "  Remediation options:"
  echo "    1. Update base images to latest patch versions"
  echo "    2. Re-run with --fix-only to focus on patchable vulns"
  echo "    3. Pin to a specific non-vulnerable version in the Dockerfile"
  exit 1
fi
