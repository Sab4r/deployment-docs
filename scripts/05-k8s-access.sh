#!/usr/bin/env bash
# Cluster access for Jenkins (C1.5): ServiceAccount jenkins-deployer restricted to namespace apim,
# dedicated kubeconfig reachable from the jenkins container (docker network of the minikube profile),
# Argo CD local account "jenkins" + API token. Writes files under ~/.apim-secrets only.
. "$(dirname "$0")/lib.sh"
load_secrets
J="$SECRETS_DIR/jenkins/secrets"; mkdir -p "$J"

kubectl apply -f "$DOCS_DIR/manifests/jenkins-deployer-rbac.yaml" >/dev/null
TOKEN="$(kubectl -n apim get secret jenkins-deployer-token -o jsonpath='{.data.token}' | base64 -d)"
CA="$(kubectl -n apim get secret jenkins-deployer-token -o jsonpath='{.data.ca\.crt}')"
NODE_IP="$(minikube ip -p "$MINIKUBE_PROFILE")"
umask 077
cat > "$J/kubeconfig" <<EOF
apiVersion: v1
kind: Config
clusters:
- name: minikube-apim
  cluster:
    server: https://$NODE_IP:8443
    certificate-authority-data: $CA
users:
- name: jenkins-deployer
  user:
    token: $TOKEN
contexts:
- name: jenkins@apim
  context: {cluster: minikube-apim, user: jenkins-deployer, namespace: apim}
current-context: jenkins@apim
EOF
log "kubeconfig for jenkins-deployer written (server https://$NODE_IP:8443)"

# Argo CD: account "jenkins" (apiKey only) declared by 02-argocd.sh values; generate its token.
kubectl -n argocd port-forward svc/argocd-server 8085:80 >/dev/null 2>&1 &
PF=$!; trap 'kill $PF 2>/dev/null' EXIT; sleep 4
argocd login localhost:8085 --username admin --password "$ARGOCD_ADMIN_PASSWORD" --plaintext --grpc-web >/dev/null
argocd account generate-token --account jenkins --grpc-web > "$J/argocd-token"
grep -q '^ARGOCD_JENKINS_TOKEN=' "$SECRETS_FILE" && sed -i '/^ARGOCD_JENKINS_TOKEN=/d' "$SECRETS_FILE"
printf 'ARGOCD_JENKINS_TOKEN=%s\n' "$(cat "$J/argocd-token")" >> "$SECRETS_FILE"
log "argocd token for account jenkins written"

# Checks (no secret printed)
kubectl --kubeconfig "$J/kubeconfig" auth can-i list pods -n apim
kubectl --kubeconfig "$J/kubeconfig" auth can-i list pods -n argocd || true
