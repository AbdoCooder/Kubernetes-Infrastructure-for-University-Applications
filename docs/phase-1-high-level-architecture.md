# Phase 1 High-Level Architecture Diagram

This draft captures the initial Kubernetes architecture proposed for the university applications platform.
It highlights the control-plane and worker-node layout, along with the core networking and storage building blocks requested for Phase 1 review.

## Included components

- External access through campus/internet networking, DNS, firewall, and load balancing
- A Kubernetes control plane with the API server, scheduler, controller manager, and etcd
- Two representative worker nodes hosting application, service, and supporting workloads
- Core networking services: ingress controller, CNI plugin, kube-proxy, and CoreDNS
- Persistent storage flow from PVCs/PVs through a CSI driver to a shared storage backend

## Files

- Source: [`phase-1-high-level-architecture.mmd`](./phase-1-high-level-architecture.mmd)
- Image export: [`phase-1-high-level-architecture.svg`](./phase-1-high-level-architecture.svg)
- PDF export: [`phase-1-high-level-architecture.pdf`](./phase-1-high-level-architecture.pdf)

## Diagram preview

![Phase 1 high-level architecture diagram](./phase-1-high-level-architecture.svg)
