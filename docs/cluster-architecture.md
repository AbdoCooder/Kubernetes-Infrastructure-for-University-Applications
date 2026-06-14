# Cluster Architecture – Kubernetes University Platform

## Overview

The university platform runs on a **3-node Minikube cluster** using the Docker driver.
The cluster simulates a production-grade multi-node topology with one control-plane
and two worker nodes, all running locally on a single machine.

---

## Node Layout

```
┌─────────────────────────────────────────────────────────┐
│                    Minikube Cluster                      │
│                  (university-cluster)                    │
│                                                         │
│  ┌──────────────────────────────────────────────────┐   │
│  │         Control-Plane Node                       │   │
│  │         university-cluster                       │   │
│  │                                                  │   │
│  │  - API Server      - Scheduler                   │   │
│  │  - Controller Mgr  - etcd                        │   │
│  │  - CoreDNS         - kube-proxy                  │   │
│  └──────────────────────────────────────────────────┘   │
│                                                         │
│  ┌─────────────────────┐  ┌─────────────────────────┐   │
│  │   Worker Node 1     │  │   Worker Node 2         │   │
│  │  university-cluster │  │  university-cluster     │   │
│  │       -m02          │  │       -m03              │   │
│  │                     │  │                         │   │
│  │  role: worker       │  │  role: worker           │   │
│  │  Student Portal     │  │  Moodle                 │   │
│  │  Library System     │  │  Shared workloads       │   │
│  └─────────────────────┘  └─────────────────────────┘   │
└─────────────────────────────────────────────────────────┘
```

---

## Cluster Specifications

| Parameter        | Value                    |
|------------------|--------------------------|
| Cluster name     | university-cluster       |
| Kubernetes ver.  | v1.30+                   |
| Driver           | docker                   |
| Nodes            | 3 (1 control + 2 workers)|
| CPUs per node    | 2                        |
| Memory per node  | 2Gi                      |
| Disk per node    | 20Gi                     |
| CNI plugin       | Kindnet (default)        |

---

## Namespaces

| Namespace      | Purpose                          |
|----------------|----------------------------------|
| student-portal | Student Portal application stack |
| moodle         | Moodle LMS application stack     |
| library        | Library Management System stack  |
| ingress-nginx  | Nginx Ingress Controller         |
| monitoring     | Metrics Server / future Rancher  |

---

## Enabled Minikube Addons

| Addon          | Purpose                                  |
|----------------|------------------------------------------|
| ingress        | Nginx Ingress Controller                 |
| metrics-server | Resource metrics for HPA and dashboards  |
| dashboard      | Kubernetes web UI (optional)             |
| storage-provisioner | Dynamic PVC provisioning (default) |

---

## Networking

```
Internet / Browser
       │
       ▼
┌─────────────────────┐
│  Nginx Ingress       │   (NodePort via minikube tunnel)
│  Controller          │
└──────────┬──────────┘
           │  Routes by hostname
    ┌──────┼──────────────────┐
    ▼      ▼                  ▼
student   moodle           library
.university.local  .university.local  .university.local
    │      │                  │
    ▼      ▼                  ▼
[ClusterIP Services]   [ClusterIP Services]
    │      │                  │
    ▼      ▼                  ▼
 Pods   Pods              Pods
```

All inter-service communication happens over ClusterIP services.
Database services are never exposed via Ingress or NodePort.

---

## Storage

The default `standard` StorageClass provided by the Minikube
`storage-provisioner` addon handles dynamic PVC provisioning.
Each PVC is backed by a hostPath volume on the node where the pod is scheduled.

| Application    | PVC Name                  | Size  | Access Mode    |
|----------------|---------------------------|-------|----------------|
| Student Portal | student-portal-db-pvc     | 5Gi   | ReadWriteOnce  |
| Moodle         | moodle-data-pvc           | 10Gi  | ReadWriteOnce  |
| Moodle         | moodle-db-pvc             | 8Gi   | ReadWriteOnce  |
| Library        | library-db-pvc            | 5Gi   | ReadWriteOnce  |
| Library        | library-uploads-pvc       | 3Gi   | ReadWriteOnce  |

---

## High Availability Behaviour

| Scenario                        | Expected Behaviour                                     |
|---------------------------------|--------------------------------------------------------|
| Application pod crashes         | Kubernetes restarts it automatically (liveness probe)  |
| Node becomes unavailable        | Pods rescheduled to healthy nodes                      |
| Rolling update triggered        | Zero-downtime update via RollingUpdate strategy        |
| Load increases                  | HPA scales replicas horizontally                       |
| Pod not yet ready               | Readiness probe gates traffic until healthy            |

---

## Local DNS (for browser access)

Add the following entries to `/etc/hosts` after running `minikube tunnel`:

```
127.0.0.1   student.university.local
127.0.0.1   moodle.university.local
127.0.0.1   library.university.local
```
