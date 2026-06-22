#!/usr/bin/env bash
# Deploy Prometheus + Grafana (kube-prometheus-stack) and Loki + Promtail (loki-stack)
# into the monitoring namespace.
#
# Usage:
#   bash scripts/setup-monitoring.sh
#
# After running:
#   Access Grafana: kubectl port-forward svc/kube-prometheus-stack-grafana 3000:80 -n monitoring
#   Username: admin    Password: University@Grafana2025
set -euo pipefail

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; BLUE='\033[0;34m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
title() { echo -e "\n${BLUE}══ $* ══${NC}"; }
die()   { echo -e "${RED}[ERROR]${NC} $*" >&2; exit 1; }

kubectl cluster-info >/dev/null 2>&1 || die "No cluster reachable"

# ── 1. Namespace ───────────────────────────────────────────────────────────────
title "Monitoring Namespace"
kubectl apply -f manifests/monitoring/namespace.yaml
info "Namespace 'monitoring' ready."

# ── 2. Helm repos ─────────────────────────────────────────────────────────────
title "Helm Repositories"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts 2>/dev/null || true
helm repo add grafana              https://grafana.github.io/helm-charts              2>/dev/null || true
helm repo update
info "Helm repos updated."

# ── 3. kube-prometheus-stack (Prometheus + Grafana + Alertmanager) ────────────
title "kube-prometheus-stack"
info "Installing kube-prometheus-stack (this takes ~3 minutes)..."
helm upgrade --install kube-prometheus-stack \
  prometheus-community/kube-prometheus-stack \
  --namespace monitoring \
  --values monitoring/kube-prometheus-stack-values.yaml \
  --version "65.5.1" \
  --wait \
  --timeout 10m

info "kube-prometheus-stack installed."

# ── 4. Loki + Promtail ────────────────────────────────────────────────────────
title "Loki + Promtail"
info "Installing loki-stack..."
helm upgrade --install loki-stack \
  grafana/loki-stack \
  --namespace monitoring \
  --values monitoring/loki-stack-values.yaml \
  --version "2.10.2" \
  --wait \
  --timeout 5m

info "Loki + Promtail installed."

# ── 5. Alerting rules ─────────────────────────────────────────────────────────
title "Alerting Rules & Dashboards"
kubectl apply -f manifests/monitoring/alerting-rules.yaml
kubectl apply -f manifests/monitoring/grafana-dashboards.yaml
kubectl apply -f manifests/monitoring/service-monitors.yaml
info "University-specific alerting rules and dashboards applied."

# ── 6. Summary ────────────────────────────────────────────────────────────────
echo ""
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo -e "${GREEN}  Monitoring Stack Deployed${NC}"
echo -e "${GREEN}════════════════════════════════════════════════════════${NC}"
echo ""
echo "  Pods:"
kubectl get pods -n monitoring --no-headers | awk '{printf "  %-50s %s\n", $1, $3}'
echo ""
echo "  ┌─ Access Grafana ──────────────────────────────────────────"
echo "  │  kubectl port-forward svc/kube-prometheus-stack-grafana 3000:80 -n monitoring"
echo "  │  → http://localhost:3000"
echo "  │  Username: admin     Password: University@Grafana2025"
echo "  └───────────────────────────────────────────────────────────"
echo ""
echo "  ┌─ Access Prometheus ────────────────────────────────────────"
echo "  │  kubectl port-forward svc/kube-prometheus-stack-prometheus 9090:9090 -n monitoring"
echo "  │  → http://localhost:9090"
echo "  └───────────────────────────────────────────────────────────"
echo ""
echo "  ┌─ Access Alertmanager ──────────────────────────────────────"
echo "  │  kubectl port-forward svc/kube-prometheus-stack-alertmanager 9093:9093 -n monitoring"
echo "  │  → http://localhost:9093"
echo "  └───────────────────────────────────────────────────────────"
echo ""
echo "  Dashboards loaded in Grafana:"
echo "    • University Platform – Overview"
echo "    • University Platform – Logs"
echo ""
echo "  Import community dashboards (optional):"
echo "    • Node Exporter Full:        ID 1860"
echo "    • Kubernetes Cluster:        ID 7249"
echo "    • Kubernetes Pod Resources:  ID 6781"
echo ""
