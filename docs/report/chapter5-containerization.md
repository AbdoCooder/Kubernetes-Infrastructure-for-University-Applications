# Chapter 5 – Implementation

> **Status:** Section 5.1 and 5.2 are draft-complete and review-ready.
> Sections 5.3–5.6 are skeleton placeholders to be filled in subsequent milestones.
> All `[INSERT ...]` markers must be replaced with actual screenshots or terminal
> output before final submission.

---

## 5.1 Docker – Containerisation

### 5.1.1 Overview

Containerisation is the first concrete step in migrating the university platform
from traditional server deployments to a cloud-native architecture. Docker was
chosen as the containerisation runtime because it is the de facto industry
standard, integrates directly with Kubernetes as the node-level container engine,
and allows developers to define the complete application environment as code
through a `Dockerfile`. The result is an image that behaves identically across
development laptops, CI runners, and the production cluster — eliminating the
"works on my machine" class of deployment failures.

Three application stacks were containerised: the Student Portal, Moodle LMS, and
the Library Management System. Each stack consists of two or three distinct
components (frontend, backend, and database), each running in its own container.
This separation follows the single-responsibility principle and allows each
component to be scaled, updated, and replaced independently.

### 5.1.2 Multi-Stage Build Strategy

All custom application images were built using Docker multi-stage builds. In a
multi-stage build, the Dockerfile defines two or more named stages. Build tools,
compilers, and development dependencies are installed only in the first stage
(the *builder*); the final stage copies only the compiled artefacts into a
minimal base image. The result is a production image that contains no build
toolchain, reducing the attack surface and final image size significantly.

`[INSERT Figure 5.1 – Diagram showing multi-stage build flow: builder stage → runtime stage with only compiled artefacts copied]`

Table 5.1 shows the base images selected for each build stage across all five
custom images.

**Table 5.1 – Base image selection per application component**

| Image | Build-stage base | Runtime-stage base | Justification |
|-------|-----------------|---------------------|---------------|
| Student Portal Frontend | `node:20-alpine` | `nginx:1.27-alpine` | Node.js provides the npm toolchain for the React build; nginx:alpine is one of the smallest production-ready web servers |
| Student Portal Backend | `python:3.12-slim` | `python:3.12-slim` | The same slim image is used in both stages; build-only packages (gcc, libpq-dev) are installed only in the builder and not copied to the runtime |
| Moodle | `alpine:3.19` | `php:8.2-apache` | Alpine is used only to download and extract the Moodle tarball; the runtime uses the official PHP-Apache image which satisfies all of Moodle's PHP extension requirements |
| Library Frontend | `node:20-alpine` | `nginx:1.27-alpine` | Same rationale as Student Portal frontend |
| Library Backend | `python:3.12-slim` | `python:3.12-slim` | Same rationale as Student Portal backend |

The `-alpine` and `-slim` variants were chosen over the full Debian-based images
to keep image sizes small. Alpine Linux images are typically 5–10 MB, compared
to 200+ MB for a full Debian image. This reduces pull time, node disk usage, and
network bandwidth, all of which matter in constrained university infrastructure.

### 5.1.3 Student Portal – Frontend Dockerfile

The frontend is a React single-page application. The Dockerfile defines two stages:

**Stage 1 (builder):** Starts from `node:20-alpine`. The `package.json` and
`package-lock.json` are copied first, before the application source, to take
advantage of Docker's layer cache. If the source code changes but dependencies
do not, Docker reuses the cached `npm ci` layer and only re-executes the
`npm run build` step. This significantly reduces build time in repeated builds.

**Stage 2 (runtime):** Starts from `nginx:1.27-alpine`. The compiled React
build artefacts from stage 1 are copied into nginx's document root. A custom
`nginx.conf` is injected that handles two responsibilities: serving the React
SPA with a `try_files` fallback so that client-side routing works correctly, and
proxying all `/api/` requests upstream to the Django backend service. Security
headers (`X-Frame-Options`, `X-Content-Type-Options`, `X-XSS-Protection`) and
gzip compression are also configured at this layer.

```dockerfile
# Stage 1: Build
FROM node:20-alpine AS builder
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --prefer-offline
COPY . .
RUN npm run build

# Stage 2: Runtime
FROM nginx:1.27-alpine AS runtime
COPY --from=builder /app/build /usr/share/nginx/html
COPY nginx.conf /etc/nginx/conf.d/default.conf
USER nginx
EXPOSE 80
```

*Listing 5.1 – Condensed Student Portal frontend Dockerfile (full version in `dockerfiles/student-portal/frontend/Dockerfile`)*

`[INSERT Figure 5.2 – Terminal output of docker build for student-portal-frontend showing layer caching on a second build]`

### 5.1.4 Student Portal – Backend Dockerfile

The backend is a Django REST API that communicates with a PostgreSQL database.
The Dockerfile uses a two-phase approach within its builder stage: system-level
build dependencies (`gcc`, `libpq-dev`) are installed first, then Python packages
are installed with `pip install --prefix=/install`. Using a prefix ensures all
installed packages land in a single directory tree that can be copied cleanly to
the runtime stage with a single `COPY --from=builder /install /usr/local`
instruction.

In the runtime stage, only `libpq5` (the PostgreSQL client runtime library) is
installed — the compiler and headers used to build `psycopg2` are left behind.
A non-privileged system user (`appuser`) is created and assigned before the
`USER` instruction, so the Django process never runs as root inside the
container. Gunicorn is used as the production WSGI server with two workers and
a 60-second request timeout, configured directly in the `CMD` instruction.

`[INSERT Figure 5.3 – docker images output showing final image sizes for all five custom images]`

### 5.1.5 Moodle – Dockerfile

Moodle presents a different containerisation challenge: it is a mature PHP
application with a large number of PHP extension dependencies and a distinct
data directory that must remain outside the web root. The Dockerfile addresses
this in two steps.

The builder stage uses `alpine:3.19` purely to download the Moodle 4.3.3 source
tarball with `curl` and extract it. Downloading in a separate stage means the
final image does not contain `curl` or the compressed archive — only the
extracted PHP source tree.

The runtime stage starts from `php:8.2-apache` and installs the eleven PHP
extensions that Moodle requires: `gd`, `intl`, `mbstring`, `opcache`,
`pdo_mysql`, `soap`, `zip`, `xmlrpc`, `exif`, and others. Apache's
`mod_rewrite` is enabled. A custom `php.ini` is injected that sets Moodle's
recommended PHP values: 256 MB memory limit, 100 MB upload size, 300-second
execution timeout, and OPcache configuration. The Moodle data directory
(`/var/moodledata`) is created and owned by `www-data`, and the Apache virtual
host is configured to deny direct web access to that directory.

`[INSERT Figure 5.4 – Screenshot of Moodle login page rendered from the container]`

### 5.1.6 Library Management System – Dockerfiles

The Library backend is a Flask application and shares the same multi-stage
pattern as the Django backend. The key difference is the upload volume: the
Flask backend serves book cover images and document files from `/app/uploads`.
This directory is created in the Dockerfile and mounted as a Kubernetes
PersistentVolumeClaim so uploads survive pod restarts.

```dockerfile
# Non-root user creation
RUN addgroup --system appgroup \
 && adduser --system --ingroup appgroup appuser \
 && chown -R appuser:appgroup /app/uploads
USER appuser
```

*Listing 5.2 – Non-root user setup in Library backend Dockerfile*

The Flask application is served by Gunicorn on port 5000. The frontend follows
the same React-to-nginx pattern as the Student Portal, with an adjusted proxy
target (`library-backend-svc:5000`) and an additional `/uploads/` proxy block
for file downloads.

### 5.1.7 Security Hardening in Docker Images

Each custom image applies the following hardening measures:

**Non-root execution.** All containers run as a non-privileged user. The nginx
image runs as the built-in `nginx` user (UID 101); Python backend images create
a `appuser` system account; Moodle runs as `www-data`. Running as root inside a
container is a significant security risk because a container escape would grant
root access to the host node.

**No secrets in images.** No passwords, API keys, or connection strings appear
in any Dockerfile or in any image layer. All sensitive configuration is injected
at runtime via Kubernetes Secrets and surfaced as environment variables. This
was verified by inspecting image history with `docker history --no-trunc`.

**Minimal final image.** Build tools are excluded from runtime images. The
`.dockerignore` file for each build context excludes `node_modules`, Python
`__pycache__`, `.env` files, test coverage directories, and `.git` to prevent
accidental inclusion of development artefacts or credentials.

**HEALTHCHECK instruction.** Every Dockerfile declares a `HEALTHCHECK` so
Docker — and by extension Kubernetes — can detect unhealthy containers
independently of the application's own health endpoint. For nginx images, a
simple `wget -qO- http://localhost/` is used. For Python backends, a `urllib`
GET against the `/health` or `/health/` endpoint is used.

### 5.1.8 Image Tagging Convention

Images are tagged following a simple semantic versioning strategy:

```
<registry>/<image-name>:<version>
<registry>/<image-name>:latest
```

For example:
```
universityproject/student-portal-frontend:1.0.0
universityproject/student-portal-frontend:latest
```

The `latest` tag always points to the most recently built stable image and is
used in development environments only. Helm chart `values.yaml` files pin a
specific version tag to ensure reproducible deployments and safe rollbacks.
Every time a container's behaviour changes — a dependency update, a config
change, a bug fix — the version tag is incremented before rebuilding.

`[INSERT Figure 5.5 – docker images listing showing all five custom images with their tags and sizes]`

A complete image catalogue with version history, base images, and Helm
`values.yaml` reference is maintained in `docs/image-registry.md`.

---

## 5.2 Kubernetes Cluster Setup

### 5.2.1 Cluster Design

The university platform runs on a three-node Minikube cluster using the Docker
driver. The cluster simulates a production-grade multi-node topology locally:
one control-plane node hosts the Kubernetes API server, `etcd`, the scheduler,
and CoreDNS; two worker nodes run the application workloads. This separation
ensures that the control-plane is not disrupted by application resource
consumption, which mirrors how production clusters are operated.

Minikube was selected over `kubeadm` on bare VMs because it provides a complete
Kubernetes environment in a single command, includes a built-in addon system for
enabling the Ingress controller and Metrics Server, and supports multi-node mode
since version 1.18. For the purpose of demonstrating all required Kubernetes
features — multi-node scheduling, rolling updates, horizontal scaling, persistent
volumes, and ingress routing — Minikube on Docker is sufficient.

`[INSERT Figure 5.6 – kubectl get nodes -o wide output showing all three nodes in Ready state]`

### 5.2.2 Automated Provisioning

Cluster provisioning is fully automated via `scripts/cluster-setup.sh`. The
script was designed to be idempotent: running it on a machine where the cluster
already exists and is running produces no changes. The provisioning sequence is:

1. Verify Docker is installed and running.
2. Install `kubectl` to `/usr/local/bin` if not present.
3. Install `minikube` to `/usr/local/bin` if not present.
4. Start `university-cluster` with three nodes, two CPUs and 2 GB RAM per
   node, using Kubernetes v1.30.0.
5. Wait for all nodes to reach the `Ready` condition.
6. Label the two worker nodes with `node-role.kubernetes.io/worker=worker`.
7. Enable the `ingress`, `metrics-server`, and `storage-provisioner` addons.
8. Create namespaces: `student-portal`, `moodle`, `library`, `monitoring`.
9. Wait for the Nginx Ingress Controller pod to become ready.

```bash
# Full cluster provisioning in one command
./scripts/cluster-setup.sh
```

*Listing 5.3 – Cluster provisioning command*

`[INSERT Figure 5.7 – Terminal output of cluster-setup.sh completing successfully]`

### 5.2.3 Cluster Validation

After provisioning, the cluster is verified by `scripts/cluster-validate.sh`,
which runs fourteen automated checks. The checks cover: tool availability,
cluster status, node count and readiness, control-plane node presence, worker
node count and labels, kube-system pod health, CoreDNS availability, Ingress
controller readiness, Metrics Server readiness, namespace existence, and default
StorageClass presence. The script exits with code 0 only when all checks pass.

`[INSERT Figure 5.8 – cluster-validate.sh output showing all 14 checks passing with green ✔ marks]`

### 5.2.4 Addon Configuration

Three Minikube addons are enabled as part of the provisioning process:

The **Nginx Ingress Controller** addon deploys an nginx-based reverse proxy in
the `ingress-nginx` namespace. It watches `Ingress` resources across all
namespaces and configures hostname-based routing rules automatically. All three
application frontends are exposed through this single entry point, each on its
own subdomain (`student.university.local`, `moodle.university.local`,
`library.university.local`).

The **Metrics Server** addon enables the `kubectl top` command and is a
prerequisite for Horizontal Pod Autoscaler (HPA) objects. Without it, HPA
cannot observe CPU utilisation and cannot make scaling decisions.

The **storage-provisioner** addon provides a default `StorageClass` named
`standard` backed by hostPath volumes. It satisfies `PersistentVolumeClaim`
requests dynamically, so Kubernetes automatically creates a `PersistentVolume`
whenever an application claims storage.

---

## 5.3 Helm Chart Development

> *To be drafted in the next milestone. Refer to `docs/report-outline.md`
> section 5.3 for the planned content.*

---

## 5.4 Rancher Installation and Configuration

> *To be drafted after Rancher milestone. Refer to `docs/rancher-setup.md`
> for reference material.*

---

## 5.5 Team Access and RBAC

> *To be drafted. Reference material: `manifests/rancher-rbac.yaml`,
> `scripts/rancher-share-access.sh`.*

---

## 5.6 Ingress Configuration

> *To be drafted. Reference material: `manifests/*/network-policy.yaml`,
> `docs/networking-registry.md`.*
