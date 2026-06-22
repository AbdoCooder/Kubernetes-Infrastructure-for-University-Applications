#!/usr/bin/env bash
# Trigger an immediate on-demand backup for one or all databases.
#
# Usage:
#   bash scripts/backup-now.sh                    # backup all 3 databases
#   bash scripts/backup-now.sh library            # library postgres only
#   bash scripts/backup-now.sh student-portal     # student-portal postgres only
#   bash scripts/backup-now.sh moodle             # moodle mariadb + data
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info() { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC}  $*"; }
die()  { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

TARGET="${1:-all}"
TIMESTAMP=$(date +%Y%m%d-%H%M%S)

trigger_backup() {
  local CRONJOB="$1"
  local NS="$2"
  local JOB_NAME="${CRONJOB}-manual-${TIMESTAMP}"

  info "Triggering ${CRONJOB} in ${NS}..."
  kubectl create job "${JOB_NAME}" \
    --from=cronjob/"${CRONJOB}" \
    -n "${NS}"

  info "Waiting for job ${JOB_NAME} to complete..."
  kubectl wait job/"${JOB_NAME}" \
    -n "${NS}" \
    --for=condition=complete \
    --timeout=300s

  info "Logs from ${JOB_NAME}:"
  kubectl logs job/"${JOB_NAME}" -n "${NS}" || true
  echo ""
}

kubectl cluster-info >/dev/null 2>&1 || die "No cluster reachable"

case "${TARGET}" in
  library)
    trigger_backup "library-db-backup" "library"
    ;;
  student-portal)
    trigger_backup "student-portal-db-backup" "student-portal"
    ;;
  moodle)
    trigger_backup "moodle-db-backup"   "moodle"
    trigger_backup "moodle-data-backup" "moodle"
    ;;
  all)
    trigger_backup "library-db-backup"          "library"
    trigger_backup "student-portal-db-backup"   "student-portal"
    trigger_backup "moodle-db-backup"           "moodle"
    trigger_backup "moodle-data-backup"         "moodle"
    ;;
  *)
    die "Unknown target '${TARGET}'. Use: library | student-portal | moodle | all"
    ;;
esac

echo -e "${GREEN}All requested backups complete.${NC}"
echo ""
echo "List backup files:"
echo "  kubectl exec -n library deploy/library-backend -- ls -lh /backup 2>/dev/null || true"
echo "  kubectl exec -it \$(kubectl get pod -n library -l component=backup -o name | head -1) -- ls -lh /backup"
