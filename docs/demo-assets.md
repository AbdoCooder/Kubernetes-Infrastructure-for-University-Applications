# Demo Assets – Capture Guide

This document lists every media asset needed for the project report and
presentation, with exact commands to reproduce each one.

Replace every `[CAPTURE ...]` marker in the report and slides with the
corresponding screenshot or recording before final submission.

---

## Tooling

### Terminal recorder (GIF/video)

**asciinema** (recommended — free, lightweight, replay-friendly):
```bash
# Install
sudo apt install asciinema         # Ubuntu/Debian
pip install asciinema              # or pip

# Record a session (120×36 is the target terminal size)
asciinema rec --cols=120 --rows=36 /tmp/demo-<scene>.cast

# Convert cast → GIF  (requires agg: https://github.com/asciinema/agg)
agg /tmp/demo-<scene>.cast docs/diagrams/demo-<scene>.gif \
  --theme monokai --font-size 14 --speed 1.5
```

**Alternative: terminalizer** (produces polished GIFs with syntax highlighting):
```bash
npm install -g terminalizer
terminalizer record /tmp/demo-<scene> --config terminalizer-config.yml
terminalizer render /tmp/demo-<scene> -o docs/diagrams/demo-<scene>.gif
```

### Screenshot
```bash
# gnome-screenshot (Linux)
gnome-screenshot --window --file=docs/diagrams/<name>.png

# scrot (lightweight CLI)
scrot -u docs/diagrams/<name>.png          # active window
scrot -s docs/diagrams/<name>.png          # select region
```

### Terminal setup before recording
```bash
# 1. Set terminal size
printf '\e[8;36;120t'                     # resize to 120 cols × 36 rows
# OR manually drag the terminal window to fill the screen

# 2. Use a clean profile: no prompt extras, dark background
export PS1='\[\033[1;32m\]\$ \[\033[0m\]'
clear

# 3. Increase font size for readability
# (set to 14 pt in your terminal emulator preferences)
```

---

## Scene Index

| Asset ID | Report reference | Type | Scene flag |
|----------|-----------------|------|-----------|
| DEMO-01 | Figure 6.1 | Screenshot | — |
| DEMO-02 | Figure 6.2 | Screenshot | — |
| DEMO-03 | Figure 6.3 | Screenshot/GIF | `--scene quota` |
| DEMO-04 | Figure 6.4 | GIF | `--scene validate` |
| DEMO-05 | Figure 6.5 | GIF | `--scene deploy` |
| DEMO-06 | Figure 6.6 | Screenshot | Rancher UI |
| DEMO-07 | Figure 6.7 | Screenshot | Rancher UI |
| DEMO-08 | Figure 6.8 | Screenshot/GIF | `--scene quota` |
| DEMO-09 | Chapter 5 Figure 5.6 | Screenshot | Cluster |
| DEMO-10 | Chapter 5 Figure 5.7 | GIF | Cluster setup |
| DEMO-11 | Chapter 5 Figure 5.8 | GIF | Cluster validate |
| DEMO-12 | Slide 06 | GIF | `--scene deploy` |
| DEMO-13 | Slide 08 (recovery) | GIF | `--scene selfheal` |
| DEMO-14 | Slide 08 (rollback) | GIF | `--scene rollback` |

---

## Capture Instructions Per Asset

---

### DEMO-01 — Helm chart directory tree
**Report:** Figure 6.1  
**Type:** Screenshot  
**Command:**
```bash
find helm-charts -type f | sort
# OR with tree (if installed):
tree helm-charts/
```
**What to show:** All three chart directories with their full template lists.

---

### DEMO-02 — Helm template render diff
**Report:** Figure 6.2  
**Type:** Screenshot  
**Command:**
```bash
helm template student-portal helm-charts/student-portal \
  --namespace student-portal \
  --show-only templates/backend.yaml | head -60
```
**What to show:** The rendered YAML output showing resolved values like
`image: universityproject/student-portal-backend:1.0.0`.

---

### DEMO-03 — Quota audit table
**Report:** Figure 6.3  
**Type:** Screenshot or GIF  
**Command:**
```bash
asciinema rec --cols=120 --rows=36 /tmp/demo-quota-audit.cast

./scripts/demo-deploy.sh --scene quota --no-pause
# OR run directly:
./scripts/rancher-quota-enforce.sh audit
```
**[CAPTURE GIF: docs/diagrams/demo-quota-audit.gif]**  
**What to show:** The utilisation table with USED / HARD / UTIL% columns for
all three namespaces.

---

### DEMO-04 — Helm chart validation
**Report:** Figure 6.4  
**Type:** GIF  
**Command:**
```bash
asciinema rec --cols=120 --rows=36 /tmp/demo-validate.cast
./scripts/demo-deploy.sh --scene validate --no-pause
agg /tmp/demo-validate.cast docs/diagrams/demo-validate.gif \
  --theme monokai --speed 1.5
```
**[CAPTURE GIF: docs/diagrams/demo-validate.gif]**  
**What to show:** `helm-validate.sh` running through lint, template, kind-check,
and dry-run for all three charts, ending with `PASS=XX  FAIL=0`.

---

### DEMO-05 — Helm deploy all apps
**Report:** Figure 6.5  
**Type:** GIF  
**Command:**
```bash
asciinema rec --cols=120 --rows=36 /tmp/demo-deploy.cast
./scripts/demo-deploy.sh --scene deploy --no-pause
agg /tmp/demo-deploy.cast docs/diagrams/demo-deploy.gif \
  --theme monokai --speed 2.0
```
**[CAPTURE GIF: docs/diagrams/demo-deploy.gif]**  
**What to show:** `helm-deploy.sh` deploying all three charts, then
`helm list --all-namespaces` showing all three as `deployed`.

---

### DEMO-06 — Rancher Apps → Charts (university-apps repo)
**Report:** Figure 6.6  
**Type:** Screenshot  
**Steps:**
1. Open `https://rancher.university.local` in browser
2. Log in as admin
3. Navigate to **☰ → Apps → Charts**
4. Filter by repository: **university-apps**
5. Take screenshot showing the three chart tiles

**[CAPTURE PNG: docs/diagrams/rancher-apps-charts.png]**

---

### DEMO-07 — Rancher Apps → Installed Apps
**Report:** Figure 6.7  
**Type:** Screenshot  
**Steps:**
1. In Rancher: **☰ → Apps → Installed Apps**
2. Verify `student-portal`, `moodle`, `library` are all listed with status
   `Deployed`
3. Take screenshot

**[CAPTURE PNG: docs/diagrams/rancher-installed-apps.png]**

---

### DEMO-08 — Per-pod resource declarations
**Report:** Figure 6.8  
**Type:** Screenshot  
**Command:**
```bash
./scripts/rancher-quota-enforce.sh pods
```
**[CAPTURE PNG: docs/diagrams/rancher-pod-resources.png]**  
**What to show:** The per-container CPU/memory request and limit table for all
three namespaces.

---

### DEMO-09 — Cluster node listing
**Report:** Chapter 5, Figure 5.6  
**Type:** Screenshot  
**Command:**
```bash
kubectl get nodes -o wide
```
**[CAPTURE PNG: docs/diagrams/cluster-nodes.png]**  
**What to show:** Three nodes (control-plane + two workers) all in `Ready` state,
with Kubernetes version and internal IPs.

---

### DEMO-10 — Cluster setup script run
**Report:** Chapter 5, Figure 5.7  
**Type:** GIF (only if cluster is being set up from scratch)  
**Command:**
```bash
asciinema rec --cols=120 --rows=36 /tmp/demo-cluster-setup.cast
./scripts/cluster-setup.sh
agg /tmp/demo-cluster-setup.cast docs/diagrams/demo-cluster-setup.gif \
  --theme monokai --speed 3.0
```
**[CAPTURE GIF: docs/diagrams/demo-cluster-setup.gif]**  
**What to show:** The setup script completing all steps and printing the final
`kubectl get nodes` output.

---

### DEMO-11 — Cluster validation
**Report:** Chapter 5, Figure 5.8  
**Type:** GIF  
**Command:**
```bash
asciinema rec --cols=120 --rows=36 /tmp/demo-cluster-validate.cast
./scripts/cluster-validate.sh
agg /tmp/demo-cluster-validate.cast docs/diagrams/demo-cluster-validate.gif \
  --theme monokai --speed 1.5
```
**[CAPTURE GIF: docs/diagrams/demo-cluster-validate.gif]**  
**What to show:** All 14 checks passing with ✔ green marks, exit code 0.

---

### DEMO-12 — Deployment demo (slides)
**Presentation:** Slide 06  
**Type:** GIF  
**Same as DEMO-05.**  
**[CAPTURE GIF: docs/diagrams/demo-deploy.gif]** (reuse)

---

### DEMO-13 — Self-healing demo
**Presentation:** Slide 08  
**Type:** GIF  
**Command:**
```bash
asciinema rec --cols=120 --rows=36 /tmp/demo-selfheal.cast
./scripts/demo-deploy.sh --scene selfheal --pause 3
agg /tmp/demo-selfheal.cast docs/diagrams/demo-selfheal.gif \
  --theme monokai --speed 1.2
```
**[CAPTURE GIF: docs/diagrams/demo-selfheal.gif]**  
**What to show:** Pod deleted → watch output showing `Terminating` then new pod
appearing in `ContainerCreating` → `Running`.

---

### DEMO-14 — Rollback demo
**Presentation:** Slide 08  
**Type:** GIF  
**Command:**
```bash
asciinema rec --cols=120 --rows=36 /tmp/demo-rollback.cast
./scripts/demo-deploy.sh --scene rollback --pause 2
agg /tmp/demo-rollback.cast docs/diagrams/demo-rollback.gif \
  --theme monokai --speed 1.5
```
**[CAPTURE GIF: docs/diagrams/demo-rollback.gif]**  
**What to show:** Bad image tag fails → automatic rollback by `--atomic` →
`helm history` shows rollback revision → pods are Running again.

---

## All-in-One Recording Session

Run all demo scenes in one terminal session for a complete recording:

```bash
# 1. Set terminal to 120×36
printf '\e[8;36;120t'
clear

# 2. Start recording
asciinema rec --cols=120 --rows=36 /tmp/demo-full.cast

# 3. Run full demo
./scripts/demo-deploy.sh --scene all --pause 3

# 4. Stop recording (Ctrl-D or exit)

# 5. Convert to GIF (large file — trim per-scene with --start/--end flags)
agg /tmp/demo-full.cast docs/diagrams/demo-full.gif \
  --theme monokai --speed 2.0
```

---

## Checklist Before Submission

- [ ] DEMO-01  `docs/diagrams/helm-chart-tree.png` or terminal screenshot
- [ ] DEMO-02  `docs/diagrams/helm-template-render.png`
- [ ] DEMO-03  `docs/diagrams/demo-quota-audit.gif` or `.png`
- [ ] DEMO-04  `docs/diagrams/demo-validate.gif`
- [ ] DEMO-05  `docs/diagrams/demo-deploy.gif`
- [ ] DEMO-06  `docs/diagrams/rancher-apps-charts.png`
- [ ] DEMO-07  `docs/diagrams/rancher-installed-apps.png`
- [ ] DEMO-08  `docs/diagrams/rancher-pod-resources.png`
- [ ] DEMO-09  `docs/diagrams/cluster-nodes.png`
- [ ] DEMO-10  `docs/diagrams/demo-cluster-setup.gif`
- [ ] DEMO-11  `docs/diagrams/demo-cluster-validate.gif`
- [ ] DEMO-13  `docs/diagrams/demo-selfheal.gif`
- [ ] DEMO-14  `docs/diagrams/demo-rollback.gif`
- [ ] All `[INSERT Figure X.X]` markers in `docs/report/chapter6-helm-automation.md` replaced
- [ ] All `[INSERT Figure X.X]` markers in `docs/report/chapter5-containerization.md` replaced
- [ ] All `[INSERT screenshot]` markers in `presentation/slide-deck.md` replaced
