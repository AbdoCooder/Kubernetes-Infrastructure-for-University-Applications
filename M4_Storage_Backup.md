# M4 – Persistent Storage & Backup Strategy

**Milestone:** M4 – Advanced Features (Issue #19)
**Status:** Complete
**Goal:** Guarantee data persistence and recovery readiness across all three university applications.

---

## 1. StorageClass

A dedicated `university-data` StorageClass is defined for all application volumes:

```yaml
# manifests/storage/storageclass.yaml
kind: StorageClass
metadata:
  name: university-data
provisioner: k8s.io/minikube-hostpath
reclaimPolicy: Retain          # PV survives PVC deletion — data is safe
allowVolumeExpansion: true
```

Key property: `reclaimPolicy: Retain` means if a PVC is deleted (e.g., accidental `kubectl delete pvc`),
the underlying PersistentVolume and its data remain until manually removed by an operator.

All PVCs across all namespaces now reference `storageClassName: university-data`.

---

## 2. StatefulSets for Databases

All three databases are converted from `Deployment` (with `strategy: Recreate`) to `StatefulSet`.

### Why StatefulSet?

| Feature | Deployment | StatefulSet |
|---|---|---|
| Stable pod DNS name | ❌ random | ✅ `pod-0.headless-svc.ns` |
| Ordered shutdown | ❌ | ✅ (pod-1 terminates before pod-0) |
| Ordered rolling update | ❌ | ✅ |
| Per-replica volume binding | ❌ | ✅ (`volumeClaimTemplates`) |
| Data loss risk during reschedule | higher | lower |

### Database StatefulSets

| App | Kind | StatefulSet Name | Headless Service | ClusterIP Service |
|---|---|---|---|---|
| library | PostgreSQL 15 | `library-db` | `library-db-headless` | `library-db-svc` |
| student-portal | PostgreSQL 15 | `student-portal-db` | `student-portal-db-headless` | `student-portal-db-svc` |
| moodle | MariaDB 10.11 | `moodle-db` | `moodle-db-headless` | `moodle-db-svc` |

**Pod DNS (stable address even after rescheduling):**
```
library-db-0.library-db-headless.library.svc.cluster.local
student-portal-db-0.student-portal-db-headless.student-portal.svc.cluster.local
moodle-db-0.moodle-db-headless.moodle.svc.cluster.local
```

### Helm: volumeClaimTemplates

In Helm charts, the StatefulSet uses `volumeClaimTemplates` to automatically provision
a PVC per pod (instead of referencing a separately created PVC). The PVC names follow
the pattern `db-data-<release-name>-db-0`:

```
db-data-library-db-0         (namespace: library)
db-data-student-portal-db-0  (namespace: student-portal)
db-data-moodle-db-0          (namespace: moodle)
```

These PVCs are created automatically on first `helm install` and are **not deleted** on
`helm uninstall` — they survive chart upgrades and removals.

### Raw manifests: pre-created PVCs

Raw manifests (`manifests/`) continue to use separately managed PVCs for compatibility.
The StatefulSet references them by name via `volumes:`. The `university-data` StorageClass
with `Retain` reclaim policy ensures data persists through pod rescheduling.

---

## 3. PVC Layout

### Application PVCs

| PVC Name | Namespace | Size | Purpose | StorageClass |
|---|---|---|---|---|
| `library-db-pvc` | library | 5 Gi | PostgreSQL data directory | university-data |
| `library-uploads-pvc` | library | 3 Gi | User-uploaded files (backend) | university-data |
| `student-portal-db-pvc` | student-portal | 5 Gi | PostgreSQL data directory | university-data |
| `moodle-db-pvc` | moodle | 8 Gi | MariaDB data directory | university-data |
| `moodle-data-pvc` | moodle | 10 Gi | Moodle application data | university-data |

### Backup PVCs

| PVC Name | Namespace | Size | Purpose |
|---|---|---|---|
| `library-backup-pvc` | library | 10 Gi | pg_dump archives (7 daily) |
| `student-portal-backup-pvc` | student-portal | 10 Gi | pg_dump archives (7 daily) |
| `moodle-backup-pvc` | moodle | 20 Gi | mysqldump + moodledata tarballs |

---

## 4. Backup Strategy

### Schedule (UTC)

| CronJob | Namespace | Schedule | What |
|---|---|---|---|
| `library-db-backup` | library | `0 2 * * *` (02:00) | `pg_dump` → `.sql.gz` |
| `student-portal-db-backup` | student-portal | `15 2 * * *` (02:15) | `pg_dump` → `.sql.gz` |
| `moodle-db-backup` | moodle | `30 2 * * *` (02:30) | `mysqldump` → `.sql.gz` |
| `moodle-data-backup` | moodle | `0 3 * * *` (03:00) | `tar -czf` moodledata → `.tar.gz` |

Staggered by 15–30 minutes to avoid overlapping I/O on the same node.

### Retention

Each CronJob keeps the **7 most recent** dumps and automatically deletes older ones.

### Security

All backup pods:
- `runAsNonRoot: true` (postgres UID 999, moodle-data UID 33)
- `allowPrivilegeEscalation: false`
- `capabilities: drop: [ALL]`
- `automountServiceAccountToken: false`
- `concurrencyPolicy: Forbid` (only one backup job runs at a time)

---

## 5. Verify Data Survives Pod Rescheduling

```bash
# 1. Write data to the library database
kubectl exec -n library statefulset/library-db -- \
  psql -U lib_user -d library_db -c "INSERT INTO test_persist VALUES (NOW());" 2>/dev/null || \
  kubectl exec -n library statefulset/library-db -- \
  psql -U lib_user -d library_db -c "CREATE TABLE IF NOT EXISTS test_persist (ts TIMESTAMP); INSERT INTO test_persist VALUES (NOW());"

# 2. Delete the pod (StatefulSet will recreate it, reattaching the same PVC)
kubectl delete pod library-db-0 -n library

# 3. Wait for the pod to restart
kubectl wait pod/library-db-0 -n library --for=condition=Ready --timeout=60s

# 4. Verify the data is still there
kubectl exec -n library statefulset/library-db -- \
  psql -U lib_user -d library_db -c "SELECT * FROM test_persist;"
```

Expected: the row inserted in step 1 is still present after pod restart.

---

## 6. Backup & Restore Workflow

### Trigger an immediate backup

```bash
# Backup all databases now
bash scripts/backup-now.sh

# Backup a single app
bash scripts/backup-now.sh library
bash scripts/backup-now.sh student-portal
bash scripts/backup-now.sh moodle
```

### List available backup files

```bash
bash scripts/restore-db.sh --app library --list
bash scripts/restore-db.sh --app student-portal --list
bash scripts/restore-db.sh --app moodle --list
```

### Restore from a backup

```bash
# Restore library PostgreSQL
bash scripts/restore-db.sh \
  --app library \
  --file library-20240101-020000.sql.gz

# Restore student-portal PostgreSQL
bash scripts/restore-db.sh \
  --app student-portal \
  --file student-portal-20240101-021500.sql.gz

# Restore moodle MariaDB
bash scripts/restore-db.sh \
  --app moodle \
  --file moodle-db-20240101-023000.sql.gz
```

> **Warning:** Restore overwrites all data in the target database. The script prompts
> for confirmation (`yes`) before proceeding.

### Check backup job history

```bash
kubectl get jobs -n library | grep backup
kubectl logs -n library -l component=backup --tail=50
```

---

## 7. Deploy

```bash
# Apply StorageClass + PVCs + StatefulSets + backup CronJobs
bash scripts/setup-storage.sh

# Verify PVCs are Bound
kubectl get pvc -n library
kubectl get pvc -n student-portal
kubectl get pvc -n moodle

# Verify StatefulSets are Ready
kubectl get statefulsets -A

# Verify backup CronJobs are scheduled
kubectl get cronjobs -n library
kubectl get cronjobs -n student-portal
kubectl get cronjobs -n moodle

# Run a manual backup now to confirm the pipeline works
bash scripts/backup-now.sh
```

---

## File Index

| File | Purpose |
|---|---|
| `manifests/storage/storageclass.yaml` | `university-data` StorageClass (Retain) |
| `manifests/library/pvc.yaml` | Library PVCs (db + uploads) with university-data |
| `manifests/student-portal/pvc.yaml` | Student-portal PVC (db) with university-data |
| `manifests/moodle/pvc.yaml` | Moodle PVCs (data + db) with university-data |
| `manifests/library/postgres.yaml` | PostgreSQL StatefulSet + headless + ClusterIP service |
| `manifests/student-portal/postgres.yaml` | PostgreSQL StatefulSet + headless + ClusterIP service |
| `manifests/moodle/mariadb.yaml` | MariaDB StatefulSet + headless + ClusterIP service |
| `manifests/backup/backup-pvcs.yaml` | Backup PVCs (10 Gi library/sp, 20 Gi moodle) |
| `manifests/backup/library-backup.yaml` | Daily pg_dump CronJob (02:00 UTC) |
| `manifests/backup/student-portal-backup.yaml` | Daily pg_dump CronJob (02:15 UTC) |
| `manifests/backup/moodle-backup.yaml` | Daily mysqldump + tar CronJobs (02:30 / 03:00 UTC) |
| `helm-charts/*/templates/postgres.yaml` | StatefulSet with `volumeClaimTemplates` |
| `helm-charts/moodle/templates/mariadb.yaml` | StatefulSet with `volumeClaimTemplates` |
| `helm-charts/*/templates/pvc.yaml` | Non-DB PVCs only (uploads, moodle-data) |
| `helm-charts/*/values.yaml` | `persistence.*.storageClass: university-data` |
| `scripts/setup-storage.sh` | One-command: StorageClass + PVCs + StatefulSets + CronJobs |
| `scripts/backup-now.sh` | Trigger immediate backup for any/all apps |
| `scripts/restore-db.sh` | Restore from a named dump file |
