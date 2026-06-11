# Application Requirements – Kubernetes University Platform

## Selected Applications

Three applications have been selected for deployment on the Kubernetes platform:

1. **Student Portal** – student-facing web application for grades, courses, and schedules
2. **Moodle** – learning management system for courses, assignments, and exams
3. **Library Management System** – book inventory, borrowing, and search for students

---

## 1. Student Portal

### Architecture

| Component  | Technology       |
|------------|------------------|
| Frontend   | Nginx / React    |
| Backend    | Node.js / Django |
| Database   | PostgreSQL 15    |

### Ports

| Component | Container Port | Protocol |
|-----------|----------------|----------|
| Frontend  | 80             | HTTP     |
| Backend   | 8000           | HTTP     |
| Database  | 5432           | TCP      |

### Environment Variables

#### Backend

| Variable        | Description                     | Source    |
|-----------------|---------------------------------|-----------|
| `DB_HOST`       | Database hostname (K8s service) | ConfigMap |
| `DB_PORT`       | Database port                   | ConfigMap |
| `DB_NAME`       | Database name                   | ConfigMap |
| `ALLOWED_HOSTS` | Allowed hostnames               | ConfigMap |
| `DEBUG`         | Debug mode flag                 | ConfigMap |
| `DB_USER`       | Database username               | Secret    |
| `DB_PASSWORD`   | Database password               | Secret    |
| `SECRET_KEY`    | Application secret key          | Secret    |

#### Database (PostgreSQL)

| Variable            | Description        | Source |
|---------------------|--------------------|--------|
| `POSTGRES_DB`       | Database name      | Secret |
| `POSTGRES_USER`     | Superuser username | Secret |
| `POSTGRES_PASSWORD` | Superuser password | Secret |

### Storage Requirements

| Volume                | Mount Path               | Size | Purpose                     |
|-----------------------|--------------------------|------|-----------------------------|
| student-portal-db-pvc | /var/lib/postgresql/data | 5Gi  | PostgreSQL data persistence |

### Ingress

- **Host:** `student.university.local`
- **Path:** `/`
- **Backend service:** `student-portal-frontend-svc:80`

---

## 2. Moodle (Learning Management System)

### Architecture

| Component   | Technology    |
|-------------|---------------|
| Application | Moodle 4.x    |
| Database    | MariaDB 10.11 |

### Ports

| Component  | Container Port | Protocol |
|------------|----------------|----------|
| Moodle App | 8080           | HTTP     |
| Database   | 3306           | TCP      |

### Environment Variables

#### Moodle Application

| Variable                   | Description                    | Source    |
|----------------------------|--------------------------------|-----------|
| `MOODLE_DATABASE_HOST`     | MariaDB hostname (K8s service) | ConfigMap |
| `MOODLE_DATABASE_PORT`     | MariaDB port                   | ConfigMap |
| `MOODLE_DATABASE_NAME`     | Moodle database name           | ConfigMap |
| `MOODLE_EMAIL`             | Admin email                    | ConfigMap |
| `MOODLE_SITE_NAME`         | Site display name              | ConfigMap |
| `MOODLE_HOST`              | Public hostname                | ConfigMap |
| `MOODLE_DATABASE_USER`     | Database username              | Secret    |
| `MOODLE_DATABASE_PASSWORD` | Database password              | Secret    |
| `MOODLE_USERNAME`          | Admin username                 | Secret    |
| `MOODLE_PASSWORD`          | Admin password                 | Secret    |

#### Database (MariaDB)

| Variable               | Description                 | Source |
|------------------------|-----------------------------|--------|
| `MYSQL_DATABASE`       | Database name               | Secret |
| `MYSQL_USER`           | Application user            | Secret |
| `MYSQL_PASSWORD`       | Application user password   | Secret |
| `MYSQL_ROOT_PASSWORD`  | Root password               | Secret |

### Storage Requirements

| Volume          | Mount Path          | Size  | Purpose                              |
|-----------------|---------------------|-------|--------------------------------------|
| moodle-data-pvc | /bitnami/moodle     | 10Gi  | Moodle application files and uploads |
| moodle-db-pvc   | /var/lib/mysql      | 8Gi   | MariaDB data persistence             |

### Ingress

- **Host:** `moodle.university.local`
- **Path:** `/`
- **Backend service:** `moodle-svc:8080`

---

## 3. Library Management System

### Architecture

| Component | Technology      |
|-----------|-----------------|
| Frontend  | Nginx / React   |
| Backend   | Flask / Node.js |
| Database  | PostgreSQL 15   |

### Ports

| Component | Container Port | Protocol |
|-----------|----------------|----------|
| Frontend  | 80             | HTTP     |
| Backend   | 5000           | HTTP     |
| Database  | 5432           | TCP      |

### Environment Variables

#### Backend

| Variable      | Description                     | Source    |
|---------------|---------------------------------|-----------|
| `DB_HOST`     | Database hostname (K8s service) | ConfigMap |
| `DB_PORT`     | Database port                   | ConfigMap |
| `DB_NAME`     | Database name                   | ConfigMap |
| `FLASK_ENV`   | Flask environment               | ConfigMap |
| `CORS_ORIGINS`| Allowed CORS origins            | ConfigMap |
| `DB_USER`     | Database username               | Secret    |
| `DB_PASSWORD` | Database password               | Secret    |
| `SECRET_KEY`  | Application secret key          | Secret    |

#### Database (PostgreSQL)

| Variable            | Description        | Source |
|---------------------|--------------------|--------|
| `POSTGRES_DB`       | Database name      | Secret |
| `POSTGRES_USER`     | Superuser username | Secret |
| `POSTGRES_PASSWORD` | Superuser password | Secret |

### Storage Requirements

| Volume              | Mount Path               | Size | Purpose                            |
|---------------------|--------------------------|------|------------------------------------|
| library-db-pvc      | /var/lib/postgresql/data | 5Gi  | PostgreSQL data persistence        |
| library-uploads-pvc | /app/uploads             | 3Gi  | Uploaded documents and book covers |

### Ingress

- **Host:** `library.university.local`
- **Path:** `/`
- **Backend service:** `library-frontend-svc:80`

---

## Summary Table

| Application        | Frontend Port | Backend Port | DB Engine  | DB Port | Total Storage |
|--------------------|---------------|--------------|------------|---------|---------------|
| Student Portal     | 80            | 8000         | PostgreSQL | 5432    | 5Gi           |
| Moodle             | 8080          | —            | MariaDB    | 3306    | 18Gi          |
| Library System     | 80            | 5000         | PostgreSQL | 5432    | 8Gi           |

---

## Deployment Constraints

- All **database services** must be `ClusterIP` only — never exposed outside the cluster.
- All passwords and secret keys must be stored in **Kubernetes Secrets**, never in ConfigMaps or image layers.
- Each application runs in its own **Kubernetes Namespace** for isolation:
  - `student-portal`
  - `moodle`
  - `library`
- Persistent Volume Claims use **ReadWriteOnce** access mode.
- All external traffic routes through the **Nginx Ingress Controller**.
- Every application container must define **resource requests and limits** for CPU and memory.
- **livenessProbe** and **readinessProbe** are required on all application containers.
- All deployments are managed through **Helm Charts** — no raw `kubectl apply` in production.

---

## Namespace and Ingress Hostname Map

| Application        | Namespace      | Ingress Hostname         |
|--------------------|----------------|--------------------------|
| Student Portal     | student-portal | student.university.local |
| Moodle             | moodle         | moodle.university.local  |
| Library System     | library        | library.university.local |
