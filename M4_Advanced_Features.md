# M4 – Advanced Features: Ingress, TLS & Network Policies

**Milestone:** M4 – Advanced Features  
**Status:** Complete  
**Goal:** Secure, segmented HTTPS exposure for all university applications.

---

## What Was Implemented

### 1. Nginx Ingress Controller

The Minikube `ingress` addon provides the Nginx Ingress Controller. It is enabled
and configured by `scripts/setup-m4.sh`. All three applications are exposed through
a single controller in the `ingress-nginx` namespace.

| Application    | HTTPS URL                          | Backend Service                    | Port |
|----------------|------------------------------------|------------------------------------|------|
| Library        | https://library.university.local   | library-frontend-svc               | 80   |
| Student Portal | https://portal.university.local    | student-portal-frontend-svc        | 80   |
| Moodle         | https://moodle.university.local    | moodle-svc                         | 8080 |

Traffic flow: `Browser → Ingress (HTTPS/443) → Service (HTTP) → Pod`

Moodle-specific Ingress settings:
- `proxy-body-size: 100m` – allows large file uploads (assignments, resources)
- `proxy-read-timeout: 300s` – tolerates slow Moodle page generation

### 2. TLS with cert-manager (Self-Signed CA)

Since the cluster runs locally (Minikube), TLS is provided by a self-signed CA
managed by [cert-manager](https://cert-manager.io/).

**Certificate chain:**

```
selfsigned-bootstrap (ClusterIssuer)
  └── university-ca (Certificate, isCA=true) → stored in cert-manager/university-ca-secret
        └── university-ca-issuer (ClusterIssuer)
              ├── library-tls (Certificate) → library namespace
              ├── student-portal-tls (Certificate) → student-portal namespace
              └── moodle-tls (Certificate) → moodle namespace
```

All leaf certificates are valid for 1 year and auto-renew 30 days before expiry.

**Import the CA to trust HTTPS locally:**
```bash
kubectl get secret university-ca-secret -n cert-manager \
  -o jsonpath='{.data.tls\.crt}' | base64 -d > university-ca.crt

# Linux
sudo cp university-ca.crt /usr/local/share/ca-certificates/university-ca.crt
sudo update-ca-certificates

# macOS
sudo security add-trusted-cert -d -r trustRoot \
  -k /Library/Keychains/System.keychain university-ca.crt
```

### 3. Restrictive NetworkPolicies

All three namespaces enforce **default-deny for both Ingress and Egress**.
Only the minimum required paths are whitelisted.

#### Traffic matrix

| Source          | Destination     | Port      | Protocol | Allowed |
|-----------------|-----------------|-----------|----------|---------|
| ingress-nginx   | frontend/app    | 80 / 8080 | TCP      | ✓       |
| frontend        | backend         | 5000/8000 | TCP      | ✓       |
| backend/app     | database        | 5432/3306 | TCP      | ✓       |
| any pod         | kube-dns        | 53        | UDP+TCP  | ✓       |
| any pod         | internet        | any       | any      | ✗       |
| namespace A     | namespace B     | any       | any      | ✗       |

#### Policy files

| Namespace      | File                                            |
|----------------|-------------------------------------------------|
| library        | `manifests/library/network-policy.yaml`         |
| student-portal | `manifests/student-portal/network-policy.yaml`  |
| moodle         | `manifests/moodle/network-policy.yaml`          |

Each file contains:
- `default-deny-all` – deny all ingress + egress on every pod
- `allow-egress-dns` – UDP/TCP 53 to kube-system (CoreDNS)
- `allow-ingress-to-frontend/app` – from ingress-nginx namespace only
- `allow-frontend-to-backend` – ingress on backend from frontend pod
- `allow-frontend-egress-to-backend` – egress from frontend to backend
- `allow-backend-to-db` – ingress on DB from backend pod
- `allow-backend-egress-to-db` – egress from backend to DB

---

## Helm Chart Changes

All three charts (`library`, `student-portal`, `moodle`) were updated:

- **New template:** `templates/ingress.yaml` – controlled by `ingress.enabled`
- **Updated template:** `templates/networkpolicy.yaml` – now includes egress rules
- **New values section:**

```yaml
ingress:
  enabled: true
  host: <app>.university.local
  clusterIssuer: university-ca-issuer
  proxyBodySize: "50m"     # library / moodle only
  proxyReadTimeout: "60"
```

To disable Ingress for a chart (e.g. internal-only deployment):
```bash
helm upgrade library ./helm-charts/library --set ingress.enabled=false
```

---

## Deployment

### Full automated setup
```bash
bash scripts/setup-m4.sh
```

### Manual step-by-step
```bash
# 1. Enable ingress controller
minikube addons enable ingress

# 2. Install cert-manager
helm repo add jetstack https://charts.jetstack.io
helm install cert-manager jetstack/cert-manager \
  --namespace cert-manager --create-namespace \
  --version v1.15.3 --set crds.enabled=true --wait

# 3. Create CA issuers
kubectl apply -f manifests/cert-manager/cluster-issuer.yaml

# 4. Create TLS certificates
kubectl apply -f manifests/cert-manager/certificates.yaml

# 5. Apply Ingress resources
kubectl apply -f manifests/ingress/

# 6. Apply NetworkPolicies
kubectl apply -f manifests/library/network-policy.yaml
kubectl apply -f manifests/student-portal/network-policy.yaml
kubectl apply -f manifests/moodle/network-policy.yaml

# 7. Add hostnames to /etc/hosts
echo "$(minikube ip)  library.university.local portal.university.local moodle.university.local" \
  | sudo tee -a /etc/hosts
```

---

## Verification

```bash
# Check certificates are issued (Ready = True)
kubectl get certificates -A

# Check Ingress resources have an ADDRESS
kubectl get ingress -A

# Check NetworkPolicies per namespace
kubectl get networkpolicies -n library
kubectl get networkpolicies -n student-portal
kubectl get networkpolicies -n moodle

# Test HTTPS access (accept self-signed cert)
curl -k https://library.university.local
curl -k https://portal.university.local
curl -k https://moodle.university.local/login/index.php

# Verify cross-namespace traffic is blocked
# (this should time out – proves isolation works)
kubectl run test --rm -it --image=busybox --restart=Never -n library -- \
  wget -qO- --timeout=5 http://student-portal-frontend-svc.student-portal.svc.cluster.local
```

---

## File Index

| File | Purpose |
|------|---------|
| `manifests/cert-manager/cluster-issuer.yaml` | SelfSigned bootstrap + CA ClusterIssuers |
| `manifests/cert-manager/certificates.yaml` | Per-app TLS Certificate objects |
| `manifests/ingress/library-ingress.yaml` | Library HTTPS Ingress |
| `manifests/ingress/student-portal-ingress.yaml` | Student Portal HTTPS Ingress |
| `manifests/ingress/moodle-ingress.yaml` | Moodle HTTPS Ingress |
| `manifests/library/network-policy.yaml` | Restrictive NetworkPolicies (library) |
| `manifests/student-portal/network-policy.yaml` | Restrictive NetworkPolicies (student-portal) |
| `manifests/moodle/network-policy.yaml` | Restrictive NetworkPolicies (moodle) |
| `helm-charts/*/templates/ingress.yaml` | Helm Ingress templates (all 3 charts) |
| `helm-charts/*/templates/networkpolicy.yaml` | Updated Helm NetworkPolicy templates |
| `scripts/setup-m4.sh` | One-command M4 deployment script |
