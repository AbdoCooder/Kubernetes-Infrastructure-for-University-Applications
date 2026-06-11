# Image Registry – University Kubernetes Platform

All application images follow this naming convention:

```
<registry>/<image-name>:<version>
```

Default registry prefix: `docker.io/universityproject`

---

## Image Catalogue

| Image Name | Dockerfile | Base Image | Port | Latest Tag |
|------------|------------|------------|------|------------|
| `student-portal-frontend` | `dockerfiles/student-portal/frontend/Dockerfile` | `nginx:1.27-alpine` | 80 | `1.0.0` |
| `student-portal-backend` | `dockerfiles/student-portal/backend/Dockerfile` | `python:3.12-slim` | 8000 | `1.0.0` |
| `moodle` | `dockerfiles/moodle/Dockerfile` | `php:8.2-apache` | 8080 | `1.0.0` |
| `library-frontend` | `dockerfiles/library/frontend/Dockerfile` | `nginx:1.27-alpine` | 80 | `1.0.0` |
| `library-backend` | `dockerfiles/library/backend/Dockerfile` | `python:3.12-slim` | 5000 | `1.0.0` |

---

## Version History

### v1.0.0 — Initial release

| Image | Full Tag | Build Date | Size | Notes |
|-------|----------|------------|------|-------|
| student-portal-frontend | `universityproject/student-portal-frontend:1.0.0` | — | — | Multi-stage React → nginx:alpine |
| student-portal-backend | `universityproject/student-portal-backend:1.0.0` | — | — | Multi-stage Python → Gunicorn/Django |
| moodle | `universityproject/moodle:1.0.0` | — | — | PHP 8.2 + Apache, Moodle 4.3.3 |
| library-frontend | `universityproject/library-frontend:1.0.0` | — | — | Multi-stage React → nginx:alpine |
| library-backend | `universityproject/library-backend:1.0.0` | — | — | Multi-stage Python → Gunicorn/Flask |

> Fill in **Build Date** and **Size** after running `scripts/build-push-images.sh`.
> Get size with: `docker images --format "{{.Repository}}:{{.Tag}} {{.Size}}"`

---

## Build & Push Commands

### Local build (Minikube – no push needed)

```bash
chmod +x scripts/build-push-images.sh
./scripts/build-push-images.sh local 1.0.0
```

Images are loaded directly into Minikube's Docker daemon.
In Helm `values.yaml` set `imagePullPolicy: Never` to use them.

### Push to Docker Hub

```bash
# Log in first
docker login

# Build and push
REGISTRY=docker.io/<your-dockerhub-username> \
  ./scripts/build-push-images.sh registry 1.0.0
```

### Build locally AND push to registry

```bash
REGISTRY=docker.io/<your-dockerhub-username> \
  ./scripts/build-push-images.sh both 1.0.0
```

---

## Image Design Decisions

### Multi-stage builds

All custom images use multi-stage builds to separate the build environment
from the runtime image. This keeps final images small and free of build tools
(compilers, dev dependencies) that are not needed at runtime.

| Image | Build stage | Runtime stage |
|-------|-------------|---------------|
| Frontend (React) | `node:20-alpine` (npm build) | `nginx:1.27-alpine` |
| Backend (Django) | `python:3.12-slim` (pip install) | `python:3.12-slim` |
| Backend (Flask) | `python:3.12-slim` (pip install) | `python:3.12-slim` |
| Moodle | `alpine:3.19` (curl + extract) | `php:8.2-apache` |

### Non-root users

| Image | Runtime user |
|-------|-------------|
| Frontend (nginx) | `nginx` (UID 101) |
| Backend (Django/Flask) | `appuser` (system user, no login shell) |
| Moodle | `www-data` |

### Health checks

Every image declares a `HEALTHCHECK` instruction so Kubernetes liveness and
readiness probes have a baseline to work from:

| Image | Health check method |
|-------|---------------------|
| Frontend | `wget -qO- http://localhost/` |
| Django backend | urllib GET on `/health/` endpoint |
| Flask backend | urllib GET on `/health` endpoint |
| Moodle | curl GET on `/login/index.php` |

### Security headers (nginx images)

Both frontend images set:
- `X-Frame-Options: SAMEORIGIN`
- `X-Content-Type-Options: nosniff`
- `X-XSS-Protection: 1; mode=block`
- `Referrer-Policy: strict-origin-when-cross-origin`

---

## Tagging Strategy

| Tag | Meaning |
|-----|---------|
| `1.0.0` | Stable release for M2 |
| `latest` | Always points to the most recent stable build |
| `dev` | Local development builds (not pushed) |

Increment the version on every change that affects the running behaviour
of the container. Use `latest` in development only — always pin a specific
version tag in Helm `values.yaml` for reproducibility.

---

## Helm values.yaml reference

Use these image references in your Helm charts:

```yaml
# student-portal/values.yaml
frontend:
  image:
    repository: universityproject/student-portal-frontend
    tag: "1.0.0"
    pullPolicy: IfNotPresent   # use Never for local Minikube builds

backend:
  image:
    repository: universityproject/student-portal-backend
    tag: "1.0.0"
    pullPolicy: IfNotPresent
```

Repeat the same pattern for `moodle` and `library` charts.
