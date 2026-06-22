#!/usr/bin/env bash
# Load-test runner: deploys k6 jobs, monitors HPA scaling, and emits a report.
set -euo pipefail

REPORT="load-test-report.txt"
TIMESTAMP=$(date '+%Y-%m-%d %H:%M:%S')

# ── helpers ──────────────────────────────────────────────────────────────────
log()  { echo "[$(date '+%H:%M:%S')] $*"; }
pass() { echo "  PASS  $*"; }
fail() { echo "  FAIL  $*"; }

apply_hpas() {
  log "Applying HPA manifests …"
  kubectl apply -f manifests/student-portal/hpa.yaml
  kubectl apply -f manifests/library/hpa.yaml
  kubectl apply -f manifests/moodle/hpa.yaml
}

start_jobs() {
  log "Submitting k6 load-test jobs …"
  # Delete stale jobs if they exist (ttlSecondsAfterFinished cleans them up, but be safe)
  kubectl delete job k6-student-portal-loadtest -n student-portal --ignore-not-found
  kubectl delete job k6-library-loadtest        -n library        --ignore-not-found
  kubectl delete job k6-moodle-loadtest         -n moodle         --ignore-not-found
  sleep 3

  kubectl apply -f manifests/loadtest/k6-student-portal.yaml
  kubectl apply -f manifests/loadtest/k6-library.yaml
  kubectl apply -f manifests/loadtest/k6-moodle.yaml
}

# Poll HPA state every 15 s while jobs run and capture snapshots
monitor_hpa() {
  local logfile="$1"
  log "HPA monitoring started (writing to $logfile) …"
  : > "$logfile"
  while true; do
    {
      echo "=== $(date '+%H:%M:%S') ==="
      kubectl get hpa -A --no-headers 2>/dev/null \
        | grep -E 'student-portal|library|moodle' || true
    } >> "$logfile"
    sleep 15
  done
}

wait_for_jobs() {
  log "Waiting for all load-test jobs to finish (timeout: 10 min) …"
  kubectl wait job/k6-student-portal-loadtest -n student-portal \
    --for=condition=complete --timeout=600s &
  kubectl wait job/k6-library-loadtest -n library \
    --for=condition=complete --timeout=600s &
  kubectl wait job/k6-moodle-loadtest -n moodle \
    --for=condition=complete --timeout=600s &
  wait
  log "All k6 jobs finished."
}

collect_logs() {
  log "Collecting k6 output …"
  SP_LOG=$(kubectl logs -n student-portal -l app=loadtest,target=student-portal 2>/dev/null || echo "(no logs)")
  LIB_LOG=$(kubectl logs -n library       -l app=loadtest,target=library        2>/dev/null || echo "(no logs)")
  MOO_LOG=$(kubectl logs -n moodle        -l app=loadtest,target=moodle         2>/dev/null || echo "(no logs)")
}

final_hpa_snapshot() {
  kubectl get hpa -A 2>/dev/null | grep -E 'NAME|student-portal|library|moodle' || true
}

# ── main ─────────────────────────────────────────────────────────────────────
HPA_LOG="hpa-monitor-$(date '+%Y%m%d-%H%M%S').log"

apply_hpas
start_jobs

# start background HPA monitor; kill it when this script exits
monitor_hpa "$HPA_LOG" &
MONITOR_PID=$!
trap "kill $MONITOR_PID 2>/dev/null || true" EXIT

wait_for_jobs
collect_logs

# give the HPA one last scrape cycle
sleep 20
kill "$MONITOR_PID" 2>/dev/null || true

HPA_FINAL=$(final_hpa_snapshot)

# ── write report ──────────────────────────────────────────────────────────────
{
cat <<HEADER
========================================================
  University Kubernetes — Load Test & Scaling Report
  Generated: ${TIMESTAMP}
========================================================

THRESHOLDS (defined in k6 scripts)
  http_req_duration   p(95) < 3000 ms  (student-portal / library)
  http_req_duration   p(95) < 5000 ms  (moodle — PHP runtime)
  http_req_failed     rate  < 5 %
  student_api_latency p(95) < 2000 ms
  book_api_latency    p(95) < 2000 ms
  moodle_page_latency p(95) < 4000 ms

LOAD PROFILE (ramp stages per application)
  Student-portal / Library
    0–30 s   → ramp to  5 VUs
   30–120 s  → sustain 20 VUs   ← HPA scale-up window
  120–180 s  → peak    40 VUs
  180–210 s  → ramp-down to 0

  Moodle (heavier PHP runtime — lower VU counts)
    0–30 s   → ramp to  3 VUs
   30–120 s  → sustain 10 VUs   ← HPA scale-up window
  120–180 s  → peak    20 VUs
  180–210 s  → ramp-down to 0

HPA CONFIGURATION
  student-portal-backend-hpa  min=1 max=3  CPU≥70 % → scale-up  (window 30 s)
  student-portal-frontend-hpa min=1 max=3  CPU≥70 % → scale-up  (window 30 s)
  library-backend-hpa         min=1 max=3  CPU≥70 % → scale-up  (window 30 s)
  library-frontend-hpa        min=1 max=3  CPU≥70 % → scale-up  (window 30 s)
  moodle-app-hpa              min=1 max=2  CPU≥75 % → scale-up  (window 60 s)

========================================================
  HPA SCALING TIMELINE (sampled every 15 s)
========================================================
HEADER

cat "$HPA_LOG"

cat <<SEP

========================================================
  FINAL HPA REPLICA STATE
========================================================
${HPA_FINAL}

========================================================
  k6 RESULTS — Student Portal
========================================================
${SP_LOG}

========================================================
  k6 RESULTS — Library
========================================================
${LIB_LOG}

========================================================
  k6 RESULTS — Moodle
========================================================
${MOO_LOG}

========================================================
  END OF REPORT
========================================================
SEP
} > "$REPORT"

log "Report written to $REPORT"
cat "$REPORT"
