#!/usr/bin/env bash
# Observability (phase 4): namespace + Grafana admin Secret (from secrets.env, never printed),
# Argo CD Applications (kube-prometheus-stack, blackbox exporter, wso2-monitoring), Grafana route.
. "$(dirname "$0")/lib.sh"
load_secrets; require_secret GRAFANA_ADMIN_PASSWORD
ensure_ns monitoring
kubectl create secret generic grafana-admin -n monitoring \
  --from-literal=admin-user=admin --from-literal=admin-password="$GRAFANA_ADMIN_PASSWORD" \
  --dry-run=client -o yaml | kapply
log "secret monitoring/grafana-admin applied"
kubectl apply -f "$DOCS_DIR/manifests/custom-gateway.yml" >/dev/null
kubectl apply -f "$DOCS_DIR/manifests/argocd-monitoring.yaml"
kubectl apply -f "$DOCS_DIR/manifests/grafana-httproute.yml"
