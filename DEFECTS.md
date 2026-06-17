# Integration Test Defect Register

**Sprint:** M4 Advanced Features  
**Test Date:** June 15, 2026  
**Tester:** team-ridha  

---

## How to use this file

Run the integration test to populate failures:
```bash
bash scripts/integration-test.sh 2>&1 | tee integration-test-output.txt
```

For each FAIL result, open an issue here with priority and owner.

---

## Severity Key

| Severity | Meaning | Must fix before? |
|---|---|---|
| P1 – Critical | Data loss, security breach, or complete service down | Before any demo |
| P2 – High | Feature broken or integration gap | Before milestone sign-off |
| P3 – Medium | Degraded behaviour, missing alert | Next sprint |
| P4 – Low | Cosmetic / documentation gap | Backlog |

---

## Open Defects

<!-- Template — copy per defect found -->

| # | Severity | Section | Description | Root Cause | Fix | Owner | Status |
|---|---|---|---|---|---|---|---|
| D-001 | P2 | #17 | Ingress IP not resolved — curl tests skipped | Minikube LoadBalancer not exposed | Run `minikube tunnel` before test or use `minikube ip` | team-ridha | Open |
| D-002 | P3 | #20 | Loki /ready returns 503 on first deploy | Loki chunk store not initialised yet | Wait 60s after install, re-run test | team-ridha | Open |

---

## Resolved Defects

| # | Section | Description | Fix Applied | Date |
|---|---|---|---|---|
| — | — | — | — | — |

---

## Cross-Component Issues

Issues that span more than one milestone or require coordination between team members:

| Issue | Affected Sections | Priority | Team Action |
|---|---|---|---|
| NetworkPolicy blocks Promtail from scraping pod logs | #17 + #20 | P2 | Add egress rule in monitoring NS to reach app pod log paths |
| Backup jobs fail if db-svc DNS not resolving across namespace | #19 + #17 | P2 | Verify NetworkPolicy allows DNS (UDP 53) from backup job pods |
| Grafana can't reach Loki if monitoring NS has restrictive PSS | #18 + #20 | P3 | Verify grafana + loki pods are PSS compliant or adjust labels |

---

## Test Execution Log

| Date | Tester | Mode | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|---|
| 2026-06-15 | team-ridha | full | — | — | — | Initial run |
