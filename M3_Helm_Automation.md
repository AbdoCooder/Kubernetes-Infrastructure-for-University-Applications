# M3 – Helm & Automation

**Project:** Kubernetes Infrastructure for University Applications
**Milestone:** M3 – Helm Charts & Deployment Automation
**Team:** Abdo · Ridha · Member 3
**Status:** Completed

---

## Overview

Milestone 3 replaced the raw Kubernetes YAML manifests from M2 with a complete
Helm chart layer and built the automation and governance infrastructure around it.
It covered three tasks: converting every manifest into parameterised Helm charts,
operationalising those charts through Rancher with resource quotas and
NetworkPolicy governance, and producing the automation chapter of the written
report together with all the demo assets needed for the presentation.

The result is a deployment system where a single command validates, deploys, or
rolls back any of the three applications, and where every resource boundary,
network policy, and release history is tracked as code.

---

## Task 14 – Convert Manifests to Helm Charts

**Goal:** Replace all raw Kubernetes manifests with maintainable, versioned Helm
charts that can be deployed, upgraded, and rolled back repeatably.

**What we did:**

We built three independent Helm charts — one per application — each following
the same internal structure. Every chart contains a `Chart.yaml` with name,
description, and semantic version; a `values.yaml` that centralises every
tunable parameter; a `_helpers.tpl` with shared named templates for labels and
resource names; and nine template files that together produce all the Kubernetes
objects the application needs.

The `values.yaml` is organised into six top-level sections. `image` pins the
repository and exact tag for every container component, so image drift is
impossible without an explicit change to the values file. `config` holds
non-sensitive environment variables that feed into the ConfigMap. `secret`
holds credential placeholders (prefilled with `ChangeMe@...` values that must
be overridden before any real deployment). `persistence` controls PVC sizes and
storage classes. `resources` declares CPU and memory requests and limits per
component. The `networkPolicy.enabled` and `resourceQuota.enabled` flags gate
the policy objects on or off, allowing the chart to be deployed without policies
for smoke-testing and then re-deployed with full governance turned on.

The `_helpers.tpl` pattern centralises label construction and name derivation so
that every template produces consistent labels and the selector fields in
Deployments, Services, and NetworkPolicies always match. The database host is
derived as `{{ .Release.Name }}-db-svc`, which means the application's
ConfigMap value is always correct regardless of what release name is chosen.

Database Deployments use `strategy: Recreate` because ReadWriteOnce PVCs can
only be held by one pod at a time. Application Deployments use `RollingUpdate`
with `maxUnavailable: 0` so upgrades are zero-downtime. Every template relies on
`{{- toYaml .Values.resources | nindent N }}` to inject resource specifications
so the same values file controls both the deployment and the namespace quota.

A two-script automation layer wraps the charts. `scripts/helm-validate.sh`
runs a three-stage pipeline — `helm lint --strict`, then `helm template` with
kind checks, then `helm upgrade --install --dry-run` — and exits non-zero on any
failure. `scripts/helm-deploy.sh` supports `install`, `upgrade`, `rollback`, and
`uninstall` actions for individual apps or all three at once. It uses `--atomic`
and `--wait` so a failed deployment is automatically reversed by Helm before the
script returns.

**Deliverables:**
- `helm-charts/student-portal/` — `Chart.yaml` · `values.yaml` · `_helpers.tpl` · `configmap.yaml` · `secret.yaml` · `pvc.yaml` · `postgres.yaml` · `backend.yaml` · `frontend.yaml` · `networkpolicy.yaml` · `resourcequota.yaml`
- `helm-charts/moodle/` — same structure with `mariadb.yaml` and `app.yaml`
- `helm-charts/library/` — same structure as student-portal
- `scripts/helm-validate.sh`
- `scripts/helm-deploy.sh`

---

## Task 15 – Rancher Helm Workflows and Namespace Quotas

**Goal:** Operationalise Helm deployments through Rancher governance: register
the charts in Rancher's Apps and Marketplace, enforce resource quotas across all
namespaces, and document every policy choice.

**What we did:**

**Rancher Apps and Marketplace integration.** Rancher's modern catalog system
uses a `ClusterRepo` custom resource (`catalog.cattle.io/v1`) to index Helm chart
repositories. We wrote the ClusterRepo manifest and a full workflow script that
packages all three charts with `helm package`, starts a local HTTP chart server
on port 8080 (accessible from inside Minikube via `host.minikube.internal`),
applies the ClusterRepo object to the cluster, and waits for Rancher to sync
the index. Once registered, team members can install, upgrade, and monitor all
three applications from the Rancher UI at **Apps → Charts** and **Apps →
Installed Apps** without using the command line. The script gracefully falls back
to `helm repo add` if Rancher CRDs are not installed, making it safe to run on
a vanilla Minikube cluster without Rancher.

**Resource quota enforcement.** Each Helm chart already includes a ResourceQuota
and a LimitRange template. A dedicated enforcement script
(`scripts/rancher-quota-enforce.sh`) complements the charts with three
operations. The `apply` step renders just the quota templates from the Helm
charts and applies them idempotently using `kubectl apply`, so quotas can be
re-applied after an accidental deletion without redeploying the whole chart. The
`audit` step queries each namespace's ResourceQuota status and prints a formatted
table of every quota dimension — CPU requests, CPU limits, memory requests,
memory limits, pod count, PVC count — alongside the current utilisation
percentage. Any dimension above 80% is flagged with a warning. The `pods` step
shows each running container's declared CPU and memory requests and limits,
alongside live `kubectl top` output when the Metrics Server is available.

Quota values were derived from the sum of individual container requests and
limits, multiplied by 1.5–2× to leave room for a rolling update surge. Moodle's
quota is sized higher than the other two because PHP-Apache consumes
significantly more memory per request than a Python Gunicorn worker. Moodle's
memory limit cap is 3 Gi compared to 2 Gi for the other two namespaces.

**Policy documentation.** The full governance document (`docs/rancher-governance.md`)
explains the Rancher project structure, how namespaces are assigned to the
University Apps project, the derivation table for every quota value with
per-component breakdowns, the LimitRange configuration and why the defaults
differ from the Deployment resource specs, the NetworkPolicy pattern and why
default-deny is applied in every namespace, and a complete operational runbook
covering the deploy, upgrade, rollback, and quota-raise workflows.

**Deliverables:**
- `manifests/rancher-governance/cluster-repo.yaml`
- `scripts/rancher-helm-workflow.sh`
- `scripts/rancher-quota-enforce.sh`
- `docs/rancher-governance.md`

---

## Task 16 – Automation Chapter and Demo Assets

**Goal:** Produce the report chapter and media assets for the deployment
automation section so the Helm work is captured at report quality and reusable
in the final presentation.

**What we did:**

**Report chapter.** We wrote the full prose draft of Chapter 6 (Helm Chart
Development and Deployment Automation), which fills in the §5.3 and §5.4
skeleton placeholders left in the M2 report. The chapter covers nine subsections:
the rationale for Helm over raw manifests, the chart directory structure, the
`_helpers.tpl` centralisation pattern, the values parameterisation strategy with
annotated YAML examples, configuration and secret separation, the database
Recreate strategy and its trade-offs, resource governance as code (NetworkPolicy
and ResourceQuota), the three-stage chart validation pipeline, and the full Helm
release lifecycle from install through upgrade to rollback. A final section maps
every deliverable to the figure number that provides evidence for it.

**Demo script.** `scripts/demo-deploy.sh` produces clean, coloured, annotated
terminal output across six independent scenes: chart validation, deploying all
three apps and listing releases, verifying the running state of every namespace,
a rollback demonstration using a deliberately bad image tag to trigger automatic
atomic rollback, a quota audit, and a self-healing demonstration where a pod is
deleted and Kubernetes replaces it. The script accepts `--scene`, `--pause`, and
`--no-pause` flags so each scene can be recorded individually or all at once.
The terminal output is designed for a 120×36 terminal and uses scene banners,
green prompt indicators, and teal headers that look clean in asciinema recordings
and GIF exports.

**Capture guide.** `docs/demo-assets.md` indexes all 14 media assets the report
and presentation require. For each asset it lists the exact command to run, the
asciinema recording invocation, the agg GIF conversion command, the target file
path under `docs/diagrams/`, and a description of what the recording should show.
Two table formats are provided: a quick scene index mapping asset IDs to report
figure numbers, and a full per-asset section with step-by-step instructions for
both terminal GIFs and browser screenshots (for Rancher UI captures). A
pre-submission checklist at the end lists every `docs/diagrams/` file that must
exist before the report is submitted.

**Presentation slides.** The existing slide deck's Helm section (§06) was
expanded from two placeholder slides to eight fully written slides: a
before-and-after comparison justifying the choice of Helm, the real chart
directory tree, annotated `values.yaml` excerpts, the validation pipeline, the
one-command deployment with a GIF placeholder, the release lifecycle table, the
resource governance summary, and a side-by-side self-healing and rollback demo
slide. The testing section was updated to replace all `[INSERT ...]` placeholders
with real commands and GIF reference markers.

**Deliverables:**
- `docs/report/chapter6-helm-automation.md`
- `scripts/demo-deploy.sh`
- `docs/demo-assets.md`
- `presentation/slide-deck.md` (updated — Helm and testing sections filled in)

---

## Milestone Deliverables Summary

| Task | Key Deliverables |
|------|-----------------|
| 14 – Helm Charts | 3 charts × 11 templates · `helm-validate.sh` · `helm-deploy.sh` |
| 15 – Rancher Governance | `cluster-repo.yaml` · `rancher-helm-workflow.sh` · `rancher-quota-enforce.sh` · `rancher-governance.md` |
| 16 – Documentation & Assets | `chapter6-helm-automation.md` · `demo-deploy.sh` · `demo-assets.md` · updated slide deck |

---

## What This Milestone Enables

With M3 complete:

- Any of the three applications can be deployed, upgraded, or rolled back with
  a single command and zero manual YAML editing.
- A failed deployment is automatically reversed by Helm's atomic mode — the
  cluster is never left in a half-upgraded state.
- Resource consumption in every namespace is capped by code-versioned quotas,
  and a single script audits utilisation across all three namespaces at once.
- Charts appear in Rancher's Apps and Marketplace so team members without CLI
  access can still manage deployments from the UI.
- The report chapter for Helm and automation is fully drafted, and every media
  asset for the presentation has a named capture instruction so teammates can
  record them against the running cluster.

The next milestone can move directly to testing, monitoring, and final report
polish, with all deployment infrastructure in place and documented.
