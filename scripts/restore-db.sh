#!/usr/bin/env bash
# Restore a database from a backup dump stored in the backup PVC.
#
# Usage:
#   bash scripts/restore-db.sh --app library --file library-20240101-020000.sql.gz
#   bash scripts/restore-db.sh --app student-portal --file student-portal-20240101-021500.sql.gz
#   bash scripts/restore-db.sh --app moodle --file moodle-db-20240101-023000.sql.gz
#   bash scripts/restore-db.sh --app library --list     # list available backups
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info() { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC}  $*"; }
die()  { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

APP=""
FILE=""
LIST_ONLY=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)    APP="$2";  shift 2 ;;
    --file)   FILE="$2"; shift 2 ;;
    --list)   LIST_ONLY=true; shift ;;
    --help|-h)
      grep '^#' "$0" | sed 's/^# *//'
      exit 0
      ;;
    *) die "Unknown argument: $1" ;;
  esac
done

[[ -z "${APP}" ]] && die "--app is required (library | student-portal | moodle)"

kubectl cluster-info >/dev/null 2>&1 || die "No cluster reachable"

# ── Resolve namespace and backup PVC ─────────────────────────────────────────
case "${APP}" in
  library)
    NS="library"
    BACKUP_PVC="library-backup-pvc"
    DB_SVC="library-db-svc"
    SECRET="library-secret"
    DB_TYPE="postgres"
    ;;
  student-portal)
    NS="student-portal"
    BACKUP_PVC="student-portal-backup-pvc"
    DB_SVC="student-portal-db-svc"
    SECRET="student-portal-secret"
    DB_TYPE="postgres"
    ;;
  moodle)
    NS="moodle"
    BACKUP_PVC="moodle-backup-pvc"
    DB_SVC="moodle-db-svc"
    SECRET="moodle-secret"
    DB_TYPE="mariadb"
    ;;
  *) die "Unknown app '${APP}'. Use: library | student-portal | moodle" ;;
esac

# ── List available backups ────────────────────────────────────────────────────
if ${LIST_ONLY}; then
  info "Launching a pod to list backups in ${BACKUP_PVC}..."
  kubectl run backup-ls-"${APP//-/}" \
    --image=alpine:3.19 \
    --restart=Never \
    --rm \
    --attach \
    -n "${NS}" \
    --overrides="{
      \"spec\": {
        \"automountServiceAccountToken\": false,
        \"securityContext\": {\"runAsNonRoot\": true, \"runAsUser\": 999},
        \"containers\": [{
          \"name\": \"ls\",
          \"image\": \"alpine:3.19\",
          \"command\": [\"ls\", \"-lht\", \"/backup\"],
          \"securityContext\": {\"allowPrivilegeEscalation\": false, \"capabilities\": {\"drop\": [\"ALL\"]}},
          \"volumeMounts\": [{\"name\": \"bak\", \"mountPath\": \"/backup\"}]
        }],
        \"volumes\": [{\"name\": \"bak\", \"persistentVolumeClaim\": {\"claimName\": \"${BACKUP_PVC}\"}}]
      }
    }"
  exit 0
fi

# ── Restore ───────────────────────────────────────────────────────────────────
[[ -z "${FILE}" ]] && die "--file is required (use --list to see available dumps)"

warn "⚠  This will overwrite the current ${APP} database with ${FILE}"
warn "   The database service will stay running — existing data will be replaced."
read -r -p "   Type 'yes' to continue: " CONFIRM
[[ "${CONFIRM}" != "yes" ]] && { info "Aborted."; exit 0; }

RESTORE_JOB="restore-${APP//-/}-$(date +%H%M%S)"

if [[ "${DB_TYPE}" == "postgres" ]]; then
  info "Restoring PostgreSQL (${APP}) from ${FILE}..."
  kubectl run "${RESTORE_JOB}" \
    --image=postgres:15-alpine \
    --restart=Never \
    --rm \
    --attach \
    -n "${NS}" \
    --env="PGPASSWORD=$(kubectl get secret ${SECRET} -n ${NS} -o jsonpath='{.data.POSTGRES_PASSWORD}' | base64 -d)" \
    --env="POSTGRES_USER=$(kubectl get secret ${SECRET} -n ${NS} -o jsonpath='{.data.POSTGRES_USER}' | base64 -d)" \
    --env="POSTGRES_DB=$(kubectl get secret ${SECRET} -n ${NS} -o jsonpath='{.data.POSTGRES_DB}' | base64 -d)" \
    --overrides="{
      \"spec\": {
        \"automountServiceAccountToken\": false,
        \"securityContext\": {\"runAsNonRoot\": true, \"runAsUser\": 999, \"fsGroup\": 999},
        \"containers\": [{
          \"name\": \"restore\",
          \"image\": \"postgres:15-alpine\",
          \"command\": [\"sh\", \"-c\",
            \"gunzip -c /backup/${FILE} | psql -h ${DB_SVC} -U \\\${POSTGRES_USER} \\\${POSTGRES_DB} && echo RESTORE_OK\"],
          \"env\": [
            {\"name\": \"PGPASSWORD\", \"valueFrom\": {\"secretKeyRef\": {\"name\": \"${SECRET}\", \"key\": \"POSTGRES_PASSWORD\"}}},
            {\"name\": \"POSTGRES_USER\", \"valueFrom\": {\"secretKeyRef\": {\"name\": \"${SECRET}\", \"key\": \"POSTGRES_USER\"}}},
            {\"name\": \"POSTGRES_DB\", \"valueFrom\": {\"secretKeyRef\": {\"name\": \"${SECRET}\", \"key\": \"POSTGRES_DB\"}}}
          ],
          \"securityContext\": {\"allowPrivilegeEscalation\": false, \"capabilities\": {\"drop\": [\"ALL\"]}},
          \"volumeMounts\": [{\"name\": \"bak\", \"mountPath\": \"/backup\"}]
        }],
        \"volumes\": [{\"name\": \"bak\", \"persistentVolumeClaim\": {\"claimName\": \"${BACKUP_PVC}\"}}]
      }
    }"
else
  info "Restoring MariaDB (moodle) from ${FILE}..."
  kubectl run "${RESTORE_JOB}" \
    --image=mariadb:10.11 \
    --restart=Never \
    --rm \
    --attach \
    -n "${NS}" \
    --overrides="{
      \"spec\": {
        \"automountServiceAccountToken\": false,
        \"securityContext\": {\"runAsNonRoot\": true, \"runAsUser\": 999, \"fsGroup\": 999},
        \"containers\": [{
          \"name\": \"restore\",
          \"image\": \"mariadb:10.11\",
          \"command\": [\"sh\", \"-c\",
            \"gunzip -c /backup/${FILE} | mysql -h ${DB_SVC} -u \\\${MYSQL_USER} -p\\\${MYSQL_PASSWORD} \\\${MYSQL_DATABASE} && echo RESTORE_OK\"],
          \"env\": [
            {\"name\": \"MYSQL_USER\", \"valueFrom\": {\"secretKeyRef\": {\"name\": \"${SECRET}\", \"key\": \"MYSQL_USER\"}}},
            {\"name\": \"MYSQL_PASSWORD\", \"valueFrom\": {\"secretKeyRef\": {\"name\": \"${SECRET}\", \"key\": \"MYSQL_PASSWORD\"}}},
            {\"name\": \"MYSQL_DATABASE\", \"valueFrom\": {\"secretKeyRef\": {\"name\": \"${SECRET}\", \"key\": \"MYSQL_DATABASE\"}}}
          ],
          \"securityContext\": {\"allowPrivilegeEscalation\": false, \"capabilities\": {\"drop\": [\"ALL\"]}},
          \"volumeMounts\": [{\"name\": \"bak\", \"mountPath\": \"/backup\"}]
        }],
        \"volumes\": [{\"name\": \"bak\", \"persistentVolumeClaim\": {\"claimName\": \"${BACKUP_PVC}\"}}]
      }
    }"
fi

info "Restore complete."
