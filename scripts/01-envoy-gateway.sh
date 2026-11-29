#!/usr/bin/env bash
# Envoy Gateway + GatewayClass/Gateway (guide §6). The TLS certificate is generated locally
# (self-signed, SAN for every hostname) and stored only in ~/.apim-secrets/tls and the cluster.
. "$(dirname "$0")/lib.sh"

EG_VERSION="${EG_VERSION:-v1.7.0}"
log "installing Envoy Gateway $EG_VERSION"
helm upgrade --install envoy-gateway oci://docker.io/envoyproxy/gateway-helm \
  --version "$EG_VERSION" -n envoy-gateway-system --create-namespace \
  --set config.envoyGateway.extensionApis.enableBackend=true \
  --set envoyGateway.gateway.experimentalFeatures.enabled=true --wait --timeout 10m >/dev/null
kubectl wait -n envoy-gateway-system deploy/envoy-gateway --for=condition=Available --timeout=300s

ensure_ns apim

TLS_DIR="$SECRETS_DIR/tls"
mkdir -p "$TLS_DIR"
# Local CA (import ca.crt once in the OS/browser trust store: *.wso2.com is HSTS-preloaded, so a bare
# self-signed certificate cannot be bypassed in Chrome). Relative paths + MSYS_NO_PATHCONV keep -subj
# intact under Git Bash and are a no-op on Linux.
if [ ! -f "$TLS_DIR/ca.crt" ]; then
  log "generating local CA apim-gitops-local-ca"
  (cd "$TLS_DIR" && MSYS_NO_PATHCONV=1 openssl req -x509 -newkey rsa:3072 -nodes -days 825     -keyout ca.key -out ca.crt -subj "/CN=apim-gitops-local-ca/O=apim-gitops (local dev)"     -addext "basicConstraints=critical,CA:TRUE,pathlen:0" -addext "keyUsage=critical,keyCertSign,cRLSign" 2>/dev/null)
  rm -f "$TLS_DIR/tls.crt"
fi
if [ ! -f "$TLS_DIR/tls.crt" ] || ! openssl verify -CAfile "$TLS_DIR/ca.crt" "$TLS_DIR/tls.crt" >/dev/null 2>&1; then
  log "issuing *.wso2.com server certificate signed by the local CA"
  (cd "$TLS_DIR" && printf '%s
' "basicConstraints=CA:FALSE" "keyUsage=critical,digitalSignature,keyEncipherment"       "extendedKeyUsage=serverAuth"       "subjectAltName=DNS:*.wso2.com,DNS:am.wso2.com,DNS:gw.wso2.com,DNS:km.wso2.com,DNS:websocket.wso2.com,DNS:websub.wso2.com,DNS:argocd.wso2.com,DNS:grafana.wso2.com" > leaf.ext     && MSYS_NO_PATHCONV=1 openssl req -newkey rsa:2048 -nodes -keyout tls.key -out tls.csr -subj "/CN=*.wso2.com/O=apim-gitops (local dev)" 2>/dev/null     && openssl x509 -req -in tls.csr -CA ca.crt -CAkey ca.key -CAcreateserial -days 397 -sha256 -extfile leaf.ext -out tls.crt 2>/dev/null     && rm -f tls.csr leaf.ext)
fi
kubectl create secret tls my-tls-secret -n apim --cert="$TLS_DIR/tls.crt" --key="$TLS_DIR/tls.key" \
  --dry-run=client -o yaml | kapply

kubectl apply -f "$DOCS_DIR/manifests/custom-gateway.yml"
kubectl wait -n apim gateway/wso2-apim-gateway --for=condition=Accepted --timeout=180s
kubectl get gateway -n apim
