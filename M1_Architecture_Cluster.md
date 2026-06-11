# M1 – Architecture & Cluster Setup

**Project:** Kubernetes Infrastructure for University Applications
**Milestone:** M1 – Foundation
**Team:** Abdo · Ridha · Member 3
**Status:** Completed

---

## Overview

Milestone 1 established the full foundation of the university Kubernetes platform.
It covered everything from choosing which applications to host, designing the cluster
architecture, setting up the management layer with Rancher, preparing the project's
presentation assets, and verifying that every team member can independently deploy
to the cluster.

The milestone was split into five tasks, each producing concrete deliverables that
the rest of the project builds on.

---

## Task 1 – Application Selection & Deployment Constraints

**Goal:** Decide which university applications to host and define exactly what each
one needs before any infrastructure work begins.

**What we did:**

We selected three applications that cover the core needs of a university environment:

- **Student Portal** – a web application for grades, course registration, and schedules,
  built with a React frontend, a Django backend, and a PostgreSQL database.
- **Moodle LMS** – the open-source learning management system used for courses,
  assignments, and online exams, backed by MariaDB.
- **Library Management System** – a system for book inventory, borrowing, and student
  search, using a Flask backend and PostgreSQL.

For each application we documented the container ports, all required environment
variables (split between non-sensitive ConfigMaps and sensitive Kubernetes Secrets),
database engine and version, and the exact storage volumes needed with their sizes
and mount paths.

We also defined the deployment constraints that apply to all three applications:
databases must never be exposed outside the cluster (ClusterIP only), all secrets
must live in Kubernetes Secrets and never in image layers, each application gets
its own isolated namespace, and all deployments must go through Helm Charts.

**Deliverable:** `docs/application-requirements.md`

---

## Task 2 – Cluster Architecture & Provisioning

**Goal:** Design and provision a working multi-node Kubernetes cluster and document
the architecture so any team member can reproduce it.

**What we did:**

We designed a three-node Minikube cluster running on the Docker driver:

- One **control-plane node** hosting the API server, scheduler, etcd, and CoreDNS.
- Two **worker nodes** that run the actual application workloads.

The cluster is named `university-cluster` and each node is allocated 2 CPUs and
2 GB of RAM. We chose Minikube because it simulates a production-grade multi-node
topology locally without requiring cloud infrastructure, which fits the university
project context.

We wrote a fully automated setup script (`cluster-setup.sh`) that installs kubectl
and minikube if they are missing, starts the cluster, labels the worker nodes,
enables the Nginx Ingress Controller and Metrics Server addons, and creates all
four application namespaces. A companion validation script (`cluster-validate.sh`)
runs 14 automated checks — node readiness, system pod health, CoreDNS, ingress
controller, metrics server, namespace existence, and storage class — and exits
with a clear PASS or FAIL.

The architecture document describes the node layout, namespace strategy, networking
flow from browser through ingress to pods, storage volumes per application, and
the high-availability behaviour (automatic pod restarts, rescheduling on node
failure, rolling updates).

**Deliverables:** `docs/cluster-architecture.md` · `docs/LOCAL_SETUP.md` ·
`scripts/cluster-setup.sh` · `scripts/cluster-validate.sh`

---

## Task 3 – Rancher Cluster Management

**Goal:** Give the whole team a centralised management interface for the cluster
and ensure each member has working kubectl access.

**What we did:**

We installed Rancher on the cluster itself using Helm. The process has two steps:
first cert-manager is deployed to handle TLS certificates, then Rancher is installed
in the `cattle-system` namespace and exposed at `https://rancher.university.local`
through the Nginx Ingress Controller. Everything is automated in a single script
(`rancher-setup.sh`) that also adds the hostname to `/etc/hosts`.

For team access we took a ServiceAccount-based approach. For each team member,
the script (`rancher-share-access.sh`) creates a Kubernetes ServiceAccount, a
long-lived token secret, and a ClusterRoleBinding — then generates a ready-to-use
kubeconfig file. Admins (Abdo and Ridha) get `cluster-admin` rights; the third
member gets the `view` ClusterRole for read-only access. The generated kubeconfig
files are excluded from git via `.gitignore` and must be shared through a secure
channel.

On the Rancher UI side, we documented how to create two projects — **University Apps**
(grouping the three application namespaces) and **Infrastructure** (ingress, monitoring)
— and how to create individual Rancher user accounts for each team member.

**Deliverables:** `docs/rancher-setup.md` · `scripts/rancher-setup.sh` ·
`scripts/rancher-share-access.sh` · `manifests/rancher-rbac.yaml`

---

## Task 4 – Report & Presentation Assets

**Goal:** Create reusable, polished assets that the team can use for every remaining
milestone — both the written report and the final presentation.

**What we did:**

We produced three documents that define the visual and structural language for the
entire project.

The **report outline** (`report-outline.md`) breaks the final written report into
eight chapters: Introduction, Background, Requirements, Architecture, Implementation,
Testing, Results, and Conclusion. Each chapter lists its sections with a short
description of what to write and which project artefact to cite, along with writing
guidelines covering figure captions, code listings, screenshot rules, and the
instruction not to copy-paste from official documentation.

The **slide deck** (`presentation/slide-deck.md`) is a complete Marp-format
presentation with a custom CSS theme embedded. It contains 26 slides covering all
ten sections of the project — from the opening title slide through objectives,
applications, architecture, cluster setup, Docker, Helm, Rancher, testing, and
conclusion. Slides that need live content (screenshots, terminal output) carry
clearly marked `[INSERT ...]` placeholders so teammates just drop in their captures
as the project progresses. The deck can be exported to PDF or PPTX with a single
Marp CLI command.

The **style guide** (`presentation/style-guide.md`) defines the complete visual
language: a five-colour palette with hex codes and contrast-safe combinations, a
typography hierarchy, four named slide layout templates with ASCII mockups,
diagram conventions with colour assignments per component type, code block rules,
screenshot guidelines, report document specifications (font, size, margins, line
spacing), and a file naming convention for all asset types.

**Deliverables:** `docs/report-outline.md` · `presentation/slide-deck.md` ·
`presentation/style-guide.md` · `docs/diagrams/` (folder for SVG exports)

---

## Task 5 – Team Deployment Readiness

**Goal:** Confirm that every team member can independently deploy a workload to
the cluster before the May 28 deadline.

**What we did:**

We created a lightweight end-to-end verification workflow. A shared pod manifest
(`manifests/test-pod.yaml`) defines a Deployment, Service, and ConfigMap in a
dedicated `team-test` namespace. The manifest uses a placeholder for the member
name so the same file works for everyone.

Each member runs a single script (`test-deployment.sh <name>`) that substitutes
their name into the manifest, applies it to the cluster, waits for the pod to
reach `Running`, checks readiness, reads the last 20 log lines and flags any
errors, and runs an HTTP connectivity check inside the container. The script
prints a clear PASS or FAIL at the end and saves the result to a temp file.

A second script (`verify-all-deployments.sh`) is run by the team lead after
everyone has deployed. It checks all three test pods at once, prints a summary
table showing each member's pod status, scheduled node, restart count, and log
errors, and gives a final `X/3 MEMBERS READY` verdict.

The tracking document (`docs/deployment-readiness.md`) is the living record for
this task. It contains step-by-step instructions, the member status table that
each person fills in, a blockers table, a resolutions section with a template for
documenting fixes, seven pre-written common issues with their exact fixes, a
cleanup command, and the team sign-off section. The task is officially done when
all three members have signed off in that document.

**Deliverables:** `docs/deployment-readiness.md` · `scripts/test-deployment.sh` ·
`scripts/verify-all-deployments.sh` · `manifests/test-pod.yaml`

---

## Milestone Deliverables Summary

| Task | Deliverable Files |
|------|-------------------|
| 1 – Application Requirements | `docs/application-requirements.md` |
| 2 – Cluster Architecture | `docs/cluster-architecture.md` · `docs/LOCAL_SETUP.md` · `scripts/cluster-setup.sh` · `scripts/cluster-validate.sh` |
| 3 – Rancher Management | `docs/rancher-setup.md` · `scripts/rancher-setup.sh` · `scripts/rancher-share-access.sh` · `manifests/rancher-rbac.yaml` |
| 4 – Report & Presentation | `docs/report-outline.md` · `presentation/slide-deck.md` · `presentation/style-guide.md` |
| 5 – Deployment Readiness | `docs/deployment-readiness.md` · `scripts/test-deployment.sh` · `scripts/verify-all-deployments.sh` · `manifests/test-pod.yaml` |

---

## What This Milestone Enables

With M1 complete, the team has:

- A clear scope (3 applications, fully specified)
- A running, validated Kubernetes cluster
- A management UI (Rancher) accessible to all members
- Individual kubectl access for every team member
- Confirmed ability for each member to deploy independently
- Reusable report and presentation templates for all future milestones

The next milestone can begin directly with Dockerising the applications and writing
the Helm charts, with no setup work remaining.
