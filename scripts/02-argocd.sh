#!/usr/bin/env bash
# Argo CD via Helm (guide §7). Admin password = ARGOCD_ADMIN_PASSWORD (bcrypt, set at install time).
. "$(dirname "$0")/lib.sh"
load_secrets; require_secret ARGOCD_ADMIN_PASSWORD

ARGO_CHART_VERSION="${ARGO_CHART_VERSION:-10.20.0}"
helm repo add argo https://argoproj.github.io/argo-helm >/dev/null 2>&1 || true
helm repo update argo >/dev/null

HASH="$(argocd account bcrypt --password "$ARGOCD_ADMIN_PASSWORD")"
log "installing Argo CD chart $ARGO_CHART_VERSION"
# Values passed through a temp file so the hash never appears on a command line.
VALUES="$(mktemp)"; trap 'rm -f "$VALUES"' EXIT
cat > "$VALUES" <<EOF
configs:
  params:
    server.insecure: true
  secret:
    argocdServerAdminPassword: "$HASH"
  cm:
    accounts.jenkins: apiKey          # CI account: token only, no UI login
    timeout.reconciliation: 60s
  rbac:
    policy.default: ""
    policy.csv: |
      p, role:ci, applications, get, */*, allow
      p, role:ci, applications, sync, */*, allow
      p, role:ci, applications, action/*, */*, allow
      p, role:ci, projects, get, *, allow
      g, jenkins, role:ci
server:
  service:
    type: NodePort                    # reachable from the jenkins container (minikube docker network)
    nodePortHttp: 30080
    nodePortHttps: 30443
dex:
  enabled: false
notifications:
  enabled: false
EOF
helm upgrade --install argocd argo/argo-cd --version "$ARGO_CHART_VERSION" -n argocd --create-namespace \
  -f "$VALUES" --wait --timeout 10m >/dev/null
kubectl -n argocd delete secret argocd-initial-admin-secret --ignore-not-found >/dev/null

kubectl apply -f "$DOCS_DIR/manifests/custom-httproute.yml"
kubectl get pods -n argocd

# CLI login through a short-lived port-forward (no tunnel/hosts needed).
kubectl -n argocd port-forward svc/argocd-server 8085:80 >/dev/null 2>&1 &
PF=$!; trap 'kill $PF 2>/dev/null; rm -f "$VALUES"' EXIT
sleep 4
argocd login localhost:8085 --username admin --password "$ARGOCD_ADMIN_PASSWORD" --plaintext --grpc-web >/dev/null
argocd version --short --grpc-web | head -2
log "argocd CLI logged in (context localhost:8085)"
