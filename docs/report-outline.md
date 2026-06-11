# Final Report Outline – Kubernetes University Platform

## Document Information

| Field      | Value                                                    |
|------------|----------------------------------------------------------|
| Title      | Kubernetes Infrastructure for University Applications    |
| Authors    | Abdo · Ridha · Member 3                                  |
| Version    | 1.0 (milestone-ready)                                    |
| Updated    | fill in before submission                                |

---

## Chapter Structure

### Chapter 1 – Introduction

**Goal:** Set the scene, justify the project, state the objectives.

Sections:
- 1.1 Context and Motivation
  - Current state of university IT infrastructure
  - Limitations of traditional server deployments
  - Why cloud-native matters for education
- 1.2 Problem Statement
  - Scalability, availability, and maintenance pain points
- 1.3 Project Objectives
  - Mirror the 8 objectives from the project specification
- 1.4 Scope and Boundaries
  - What is included (3 apps, local cluster, Helm, Rancher)
  - What is excluded (cloud provider, real users, CI/CD pipelines)
- 1.5 Report Structure
  - One-paragraph roadmap of the remaining chapters

**Key artefacts to cite:** project specification, `docs/application-requirements.md`

---

### Chapter 2 – Background and Related Work

**Goal:** Ground the project in existing technology and academic context.

Sections:
- 2.1 Containerisation with Docker
  - Images, containers, layers, Dockerfile
- 2.2 Container Orchestration with Kubernetes
  - Pods, Deployments, Services, ConfigMaps, Secrets, PVCs
  - Control-plane vs worker nodes
- 2.3 Helm – Kubernetes Package Manager
  - Charts, values, releases, upgrades
- 2.4 Rancher – Cluster Management Platform
  - Projects, RBAC, monitoring
- 2.5 Ingress and Service Exposure
  - Nginx Ingress Controller, hostname-based routing
- 2.6 Comparable University Infrastructure Projects
  - Brief review of 2–3 similar academic deployments (cite papers or reports)

**Key artefacts to cite:** Kubernetes docs, Helm docs, Rancher docs, 2–3 academic papers

---

### Chapter 3 – Requirements Analysis

**Goal:** Define what the system must do, referencing the detailed requirements document.

Sections:
- 3.1 Stakeholders
  - Students, faculty, IT administrators, development team
- 3.2 Functional Requirements
  - Per-application: Student Portal, Moodle, Library System
  - Infrastructure requirements (ingress, storage, secrets)
- 3.3 Non-Functional Requirements
  - Scalability, availability, reliability, security, maintainability
- 3.4 Deployment Constraints
  - Namespace isolation, ClusterIP-only databases, Helm-only deployments
- 3.5 Application Selection Justification
  - Why these 3 applications were chosen

**Key artefacts to cite:** `docs/application-requirements.md`

---

### Chapter 4 – System Architecture Design

**Goal:** Describe the full platform architecture before implementation details.

Sections:
- 4.1 Overall Architecture Overview
  - Layers: container → Kubernetes → Helm → Rancher → Ingress → Storage → Security
- 4.2 Cluster Design
  - 3-node topology (1 control-plane + 2 workers)
  - Node specifications and roles
- 4.3 Namespace Strategy
  - One namespace per application, monitoring and ingress namespaces
- 4.4 Networking Design
  - Ingress → ClusterIP → Pod flow diagram
  - DNS hostname map
- 4.5 Storage Architecture
  - PVC per application, StorageClass, data persistence strategy
- 4.6 Security Architecture
  - Kubernetes Secrets, RBAC, network isolation of databases
- 4.7 Architecture Diagram
  - Include the high-level diagram from `docs/phase-1-high-level-architecture.pdf`

**Key artefacts to cite:** `docs/cluster-architecture.md`, `docs/phase-1-high-level-architecture.pdf`

---

### Chapter 5 – Implementation

**Goal:** Document what was built and how, in enough detail to reproduce it.

This chapter has one section per major technology layer.

#### 5.1 Docker – Containerisation
- Dockerfile strategy for each application component
- Base image selection rationale
- Multi-stage builds (if used)
- Image tagging convention

#### 5.2 Kubernetes Cluster Setup
- Minikube multi-node provisioning
- Node labelling and role assignment
- Addon configuration (ingress, metrics-server)
- Reference: `scripts/cluster-setup.sh`

#### 5.3 Helm Chart Development
- Chart structure overview (`templates/`, `values.yaml`)
- One sub-section per application:
  - Student Portal Helm chart
  - Moodle Helm chart
  - Library System Helm chart
- Secrets management within charts
- Ingress template

#### 5.4 Rancher Installation and Configuration
- cert-manager installation
- Rancher Helm deployment
- Project and namespace organisation
- Reference: `scripts/rancher-setup.sh`, `docs/rancher-setup.md`

#### 5.5 Team Access and RBAC
- ServiceAccount-based kubeconfig generation
- ClusterRoleBinding assignments
- Reference: `manifests/rancher-rbac.yaml`, `scripts/rancher-share-access.sh`

#### 5.6 Ingress Configuration
- Nginx Ingress Controller
- Hostname-based routing rules for all 3 applications
- `/etc/hosts` local DNS resolution

---

### Chapter 6 – Testing and Validation

**Goal:** Demonstrate that the platform works as specified.

Sections:
- 6.1 Cluster Validation
  - Output of `scripts/cluster-validate.sh`
  - Node readiness, system pod health, addon status
- 6.2 Application Deployment Tests
  - Helm install for each application
  - Pod readiness verification
  - Service endpoint reachability
- 6.3 Persistent Storage Tests
  - Write data → delete pod → recreate pod → data survives
- 6.4 Automatic Recovery Test
  - Kill a pod manually → Kubernetes restarts it
  - Screenshot or terminal output included
- 6.5 Horizontal Scaling Test
  - `kubectl scale` or HPA trigger
  - Before/after replica count
- 6.6 Ingress Routing Tests
  - Each hostname resolves to the correct application
- 6.7 Access Control Tests
  - Admin kubeconfig: full access confirmed
  - View-only kubeconfig: write attempt rejected

---

### Chapter 7 – Results and Discussion

**Goal:** Reflect on outcomes, compare against objectives, identify limitations.

Sections:
- 7.1 Objectives Achievement Summary
  - Table mapping each objective to its evidence
- 7.2 Performance Observations
  - Resource usage under normal and scaled conditions
- 7.3 Challenges Encountered
  - Technical difficulties and how they were resolved
- 7.4 Limitations
  - Minikube vs production cluster
  - Single-machine resource constraints
  - No real SSL certificate (self-signed)
- 7.5 Comparison with Traditional Deployment
  - Side-by-side comparison table

---

### Chapter 8 – Conclusion and Future Work

**Goal:** Close the report and suggest extensions.

Sections:
- 8.1 Summary of Contributions
- 8.2 Lessons Learned
- 8.3 Future Work
  - CI/CD pipeline integration (GitHub Actions, ArgoCD)
  - Migration to a cloud provider (EKS, GKE, AKS)
  - Monitoring stack (Prometheus + Grafana)
  - Real TLS certificates (Let's Encrypt)
  - GitOps workflow

---

### References

- IEEE or APA format (confirm with supervisor)
- Include all Kubernetes, Helm, Rancher, Docker official documentation
- Include any academic papers cited in Chapter 2

---

### Appendices

| Appendix | Content |
|----------|---------|
| A | Full Helm chart listings |
| B | Full Kubernetes manifest listings |
| C | `cluster-setup.sh` script |
| D | `cluster-validate.sh` output |
| E | `rancher-setup.sh` script |
| F | Gantt chart / project timeline |

---

## Writing Guidelines

- Each section should be at minimum 1 full page in the submitted document.
- Every diagram must have a figure number and caption.
- Every code listing must have a listing number and description.
- Screenshots must include a visible timestamp or context caption.
- Do not copy-paste documentation verbatim — explain in your own words.
- Cross-reference artefacts using the file paths shown above.
