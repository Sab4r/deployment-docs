#!/usr/bin/env bash
# Start (or create) the Minikube cluster used by the project. Idempotent.
# Profile defaults to "apim" so an existing "minikube" profile with other sizing is left untouched.
. "$(dirname "$0")/lib.sh"

if minikube status -p "$MINIKUBE_PROFILE" >/dev/null 2>&1; then
  log "minikube profile $MINIKUBE_PROFILE already running"
else
  log "starting minikube profile $MINIKUBE_PROFILE (8 GiB, 4 CPU)"
  minikube start -p "$MINIKUBE_PROFILE" --driver=docker --memory=8192 --cpus=4 \
    --addons=metrics-server
fi
minikube addons enable metrics-server -p "$MINIKUBE_PROFILE" >/dev/null
kubectl config use-context "$MINIKUBE_PROFILE" >/dev/null
kubectl wait --for=condition=Ready node --all --timeout=300s
kubectl get nodes -o wide
