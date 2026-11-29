#!/usr/bin/env bash
# Namespace apim + application Secret apim-secret + Docker Hub pull secret (guide §9.1/9.1b).
# Values come from ~/.apim-secrets/secrets.env; nothing is printed.
. "$(dirname "$0")/lib.sh"
load_secrets
require_secret WSO2_ADMIN_PASSWORD; require_secret WSO2_ENCRYPTION_KEY

ensure_ns apim

ARGS=(--from-literal=adminPassword="$WSO2_ADMIN_PASSWORD" --from-literal=encryptionKey="$WSO2_ENCRYPTION_KEY")
# Phase 3 (MySQL): DB passwords join the same Secret when present.
if [ -n "${MYSQL_APIM_PASSWORD:-}" ]; then
  ARGS+=(--from-literal=apimDBPassword="$MYSQL_APIM_PASSWORD" --from-literal=sharedDBPassword="$MYSQL_APIM_PASSWORD")
fi
if [ -n "${MYSQL_ROOT_PASSWORD:-}" ]; then
  ARGS+=(--from-literal=mysqlRootPassword="$MYSQL_ROOT_PASSWORD")
fi
kubectl create secret generic apim-secret -n apim "${ARGS[@]}" --dry-run=client -o yaml | kapply
log "secret apim/apim-secret applied"

if [ -n "${DOCKERHUB_TOKEN:-}" ] && [ -n "${DOCKERHUB_USER:-}" ]; then
  kubectl create secret docker-registry dockerhub-pull-secret -n apim \
    --docker-server=https://index.docker.io/v1/ --docker-username="$DOCKERHUB_USER" \
    --docker-password="$DOCKERHUB_TOKEN" --dry-run=client -o yaml | kapply
  log "secret apim/dockerhub-pull-secret applied"
else
  log "DOCKERHUB_USER/TOKEN missing: pull secret skipped (private image will not pull)"
fi
kubectl describe secret -n apim apim-secret | sed -n '/^Data/,$p'
