# M2 – Containerization

**Project:** Kubernetes Infrastructure for University Applications
**Milestone:** M2 – Containerization & Baseline Deployment
**Team:** Abdo · Ridha · Member 3
**Status:** Completed

---

## Overview

Milestone 2 took the three selected applications from the requirements document
and turned them into running workloads inside the Kubernetes cluster. It covered
four tasks: writing production-grade Dockerfiles, deploying the apps with
Kubernetes manifests, stabilizing networking and image pull behavior, and
documenting the entire process for the project report.

---

## Task 1 – Create Dockerfiles and Publish Images

**Goal:** Containerize all three applications with production-minded Dockerfiles.

**What we did:**

We wrote five custom Dockerfiles — one per application component that requires
a custom image. All five use multi-stage builds, meaning the build environment
(compilers, npm, pip) is completely separated from the final runtime image.
Only the compiled artefacts are copied into the runtime stage, keeping images
small and free of unnecessary tooling.

The two React frontends (Student Portal and Library) follow the same pattern:
a `node:20-alpine` stage runs `npm ci` and `npm run build`, then the compiled
output is copied into an `nginx:1.27-alpine` runtime image alongside a custom
`nginx.conf` that handles SPA routing and proxies `/api/` requests to the
backend service.

The two Python backends (Django for Student Portal, Flask for Library) use
`python:3.12-slim` for both stages. Build dependencies like `gcc` and `libpq-dev`
are installed in the builder to compile `psycopg2`, but the final runtime image
only carries `libpq5`. Gunicorn is used as the production WSGI server in both.

Moodle is handled differently because it is a third-party PHP application. An
`alpine:3.19` stage downloads and extracts the Moodle 4.3.3 tarball, and the
runtime is `php:8.2-apache` with all required PHP extensions installed. A custom
`php.ini` injects Moodle's recommended memory and upload size settings, and the
Apache virtual host blocks direct access to the Moodle data directory.

Every Dockerfile applies the same security baseline: the container process runs
as a non-root user, no secrets are baked into any layer, `.dockerignore` files
exclude dev artefacts and `.env` files, and a `HEALTHCHECK` instruction is
declared so Kubernetes can detect unhealthy containers independently.

Images are tagged following semantic versioning (`<registry>/<name>:1.0.0`).
A build-and-push script (`scripts/build-push-images.sh`) supports three modes:
`local` to load images directly into Minikube's Docker daemon without a registry,
`registry` to build and push to Docker Hub, and `both` to do both at once.

**Deliverables:**
- `dockerfiles/student-portal/frontend/Dockerfile` + `.dockerignore`
- `dockerfiles/student-portal/backend/Dockerfile` + `.dockerignore`
- `dockerfiles/student-portal/nginx.conf`
- `dockerfiles/moodle/Dockerfile` + `.dockerignore` + `php.ini` + `moodle-apache.conf`
- `dockerfiles/library/frontend/Dockerfile` + `.dockerignore`
- `dockerfiles/library/backend/Dockerfile` + `.dockerignore`
- `dockerfiles/library/nginx.conf`
- `scripts/build-push-images.sh`
- `docs/image-registry.md`

---

## Task 2 – Deploy Baseline Kubernetes Manifests

**Goal:** Run all three applications in Kubernetes using Deployment and Service
manifests.

**What we did:**

We created a full set of Kubernetes manifests for each application, organized
into per-app subdirectories under `manifests/`. Every application follows the
same seven-file structure:

A **Namespace** manifest gives each app an isolated environment. A **ConfigMap**
holds all non-sensitive configuration such as database hostnames, ports, and
environment flags. A **Secret** (using `stringData` to avoid manual base64
encoding) holds all credentials — database passwords, Django/Flask secret keys,
and MariaDB root passwords. A **PersistentVolumeClaim** manifest requests the
exact storage volumes specified in the requirements document.

The **database deployment** (PostgreSQL for Student Portal and Library, MariaDB
for Moodle) uses a `Recreate` rollout strategy because ReadWriteOnce PVCs can
only be mounted by one pod at a time. Both liveness and readiness probes are
declared using database-native health commands (`pg_isready` for PostgreSQL,
`mysqladmin ping` for MariaDB). The **backend** and **frontend deployments** use
`RollingUpdate` so they can be updated with zero downtime.

All services are `ClusterIP` — databases are never exposed outside the cluster.
Every container specifies `resources.requests` and `resources.limits` for both
CPU and memory, and every application container carries liveness and readiness
probes. Custom images use `imagePullPolicy: IfNotPresent` so local Minikube
builds are used without attempting an unnecessary registry pull.

A deploy script (`scripts/deploy-manifests.sh`) applies all manifests in the
correct dependency order and waits for each rollout to complete. A companion
validation script (`scripts/validate-endpoints.sh`) checks pod readiness, PVC
binding, TCP service reachability, and HTTP responses from inside the cluster
using `kubectl exec`.

**Deliverables:**
- `manifests/student-portal/` — 7 YAML files
- `manifests/moodle/` — 6 YAML files
- `manifests/library/` — 7 YAML files
- `scripts/deploy-manifests.sh`
- `scripts/validate-endpoints.sh`

---

## Task 3 – Networking and Private Registry Setup

**Goal:** Stabilize networking and image pull behavior so deployments are
reliable and communication between pods is correctly controlled.

**What we did:**

**NetworkPolicy.** We added a `network-policy.yaml` to each namespace that
implements a default-deny-ingress baseline and then explicitly opens only the
required communication paths. The Nginx Ingress Controller (in the
`ingress-nginx` namespace) is the only source allowed to reach the frontend on
port 80. The frontend pod is the only source allowed to reach the backend.
The backend pod is the only source allowed to reach the database. Everything
else — including cross-namespace database access — is silently dropped. This
means a compromised pod in the `library` namespace cannot reach the
`student-portal` database even if it tries.

**ResourceQuota and LimitRange.** Each namespace got a `ResourceQuota` that
caps total CPU and memory consumption, and a `LimitRange` that auto-injects
default requests and limits into any container that omits them. This prevents
a single namespace from consuming all node resources and protects the cluster
from unbounded pod scheduling. Moodle's quota is sized more generously because
PHP and Apache together require more memory than the Python backends.

**Registry secrets.** A script (`scripts/setup-registry-secret.sh`) automates
the creation of a `regcred` imagePullSecret in all three namespaces. It reads
credentials from environment variables, creates the secret, and patches all
custom-image deployments to reference it. For local Minikube builds this step
is not needed; it becomes relevant when images are pushed to and pulled from a
private Docker Hub repository.

**Networking validation.** A comprehensive validation script
(`scripts/validate-networking.sh`) was written to verify the entire networking
stack: CoreDNS health, DNS resolution from pod to service, TCP reachability
on every allowed path, image pull error detection, NetworkPolicy enforcement,
ResourceQuota existence, and cross-namespace isolation. It exits with code 0
only when all checks pass, making it safe to use in a future CI pipeline.

A complete guide (`docs/networking-registry.md`) documents the traffic flow
for each application, explains both image pull scenarios (local vs registry),
and provides a resource tuning reference with a symptom-to-fix table.

**Deliverables:**
- `manifests/student-portal/network-policy.yaml` + `resource-quota.yaml`
- `manifests/moodle/network-policy.yaml` + `resource-quota.yaml`
- `manifests/library/network-policy.yaml` + `resource-quota.yaml`
- `scripts/setup-registry-secret.sh`
- `scripts/validate-networking.sh`
- `docs/networking-registry.md`

---

## Task 4 – Containerization Documentation for Report

**Goal:** Capture the containerization process at report quality so the first
report section is review-ready.

**What we did:**

We wrote the full prose draft of Chapter 5 (Implementation), covering sections
5.1 (Docker – Containerisation) and 5.2 (Kubernetes Cluster Setup) in academic
style. The text is written in the third person, justifies every design decision,
references all code listings and figures by number, and includes `[INSERT ...]`
placeholders for screenshots and terminal captures that teammates fill in during
testing.

Section 5.1 covers: the rationale for containerisation, multi-stage build
strategy with a comparison table of all base images, a per-Dockerfile walkthrough
for each of the five images, security hardening measures applied across all
images, and the image tagging convention. Section 5.2 covers: the cluster design
rationale, the automated provisioning sequence, cluster validation, and the
purpose of each enabled addon.

A build-and-deploy workflow document (`docs/build-deploy-workflow.md`) serves as
both a step-by-step operational guide and an evidence tracker with 14 numbered
`[CAPTURE]` items, each mapped to the report section that needs it and a
consistent file naming convention for screenshots. A review checklist
(`docs/report/review-checklist.md`) lists the specific prose quality, content
coverage, and evidence requirements that must be satisfied before a chapter
section is handed to the supervisor or a teammate for review.

**Deliverables:**
- `docs/report/chapter5-containerization.md`
- `docs/report/review-checklist.md`
- `docs/build-deploy-workflow.md`

---

## Milestone Deliverables Summary

| Task | Key Deliverables |
|------|-----------------|
| 1 – Dockerfiles & Images | 5 Dockerfiles · 5 `.dockerignore` · 2 nginx.conf · php.ini · `build-push-images.sh` · `image-registry.md` |
| 2 – Kubernetes Manifests | 20 YAML manifests · `deploy-manifests.sh` · `validate-endpoints.sh` |
| 3 – Networking & Registry | 6 policy/quota YAMLs · `setup-registry-secret.sh` · `validate-networking.sh` · `networking-registry.md` |
| 4 – Report Documentation | `chapter5-containerization.md` · `review-checklist.md` · `build-deploy-workflow.md` |

---

## What This Milestone Enables

With M2 complete:

- All three applications have production-grade container images with security
  hardening, multi-stage builds, and health checks.
- All applications are deployable to the cluster with a single command and
  verifiable with two validation scripts.
- Inter-pod communication is locked down by NetworkPolicy and resource
  consumption is capped by ResourceQuota.
- The team has a review-ready report chapter for the containerization section
  and a clear evidence checklist to fill in during live demos.

The next milestone can move directly to writing Helm Charts to replace the raw
manifests with parameterized, versioned packages.
