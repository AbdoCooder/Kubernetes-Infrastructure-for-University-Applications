#!/usr/bin/env bash
# Apply StorageClass, PVCs, and backup CronJobs for M4 #19.
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info() { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn() { echo -e "${YELLOW}[WARN]${NC}  $*"; }
die()  { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

kubectl cluster-info >/dev/null 2>&1 || die "No cluster reachable"

# ── 1. StorageClass ────────────────────────────────────────────────────────────
info "Applying university-data StorageClass..."
kubectl apply -f manifests/storage/storageclass.yaml
kubectl get storageclass university-data

# ── 2. PVCs ───────────────────────────────────────────────────────────────────
info "Applying application PVCs..."
kubectl apply -f manifests/library/pvc.yaml
kubectl apply -f manifests/student-portal/pvc.yaml
kubectl apply -f manifests/moodle/pvc.yaml

info "Applying backup PVCs..."
kubectl apply -f manifests/backup/backup-pvcs.yaml

# ── 3. StatefulSets ───────────────────────────────────────────────────────────
info "Applying database StatefulSets..."
kubectl apply -f manifests/library/postgres.yaml
kubectl apply -f manifests/student-portal/postgres.yaml
kubectl apply -f manifests/moodle/mariadb.yaml

info "Waiting for databases to be ready..."
kubectl rollout status statefulset/library-db         -n library         --timeout=120s
kubectl rollout status statefulset/student-portal-db  -n student-portal  --timeout=120s
kubectl rollout status statefulset/moodle-db          -n moodle          --timeout=120s

# ── 4. Backup CronJobs ────────────────────────────────────────────────────────
info "Applying backup CronJobs..."
kubectl apply -f manifests/backup/library-backup.yaml
kubectl apply -f manifests/backup/student-portal-backup.yaml
kubectl apply -f manifests/backup/moodle-backup.yaml

# ── 5. Summary ────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Storage & Backup Setup Complete${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo ""
echo "  PVCs:"
kubectl get pvc -A --field-selector=metadata.namespace!=kube-system 2>/dev/null | \
  grep -E 'library|student-portal|moodle' || true
echo ""
echo "  StatefulSets:"
kubectl get statefulsets -n library -n student-portal -n moodle 2>/dev/null || \
  kubectl get statefulsets -A | grep -E 'library|student-portal|moodle'
echo ""
echo "  Backup CronJobs:"
kubectl get cronjobs -n library -n student-portal -n moodle 2>/dev/null || \
  kubectl get cronjobs -A | grep -E 'library|student-portal|moodle'
echo ""
echo "  Manual backup: bash scripts/backup-now.sh"
echo "  Restore:       bash scripts/restore-db.sh --help"
echo ""
