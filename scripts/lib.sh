#!/usr/bin/env bash
# Shared helpers for the C1 infrastructure scripts (bash, Linux / Git Bash).
# Secrets are read from ~/.apim-secrets/secrets.env and never echoed.
set -euo pipefail

SECRETS_DIR="${APIM_SECRETS_DIR:-$HOME/.apim-secrets}"
SECRETS_FILE="$SECRETS_DIR/secrets.env"
DOCS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MINIKUBE_PROFILE="${MINIKUBE_PROFILE:-apim}"
export MINIKUBE_PROFILE

log()  { printf '\033[1;34m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2; exit 1; }

load_secrets() {
  [ -f "$SECRETS_FILE" ] || die "missing $SECRETS_FILE (see runbook: secrets)"
  set -a
  # shellcheck disable=SC1090
  . "$SECRETS_FILE"
  set +a
}

require_secret() {
  local name="$1"
  [ -n "${!name:-}" ] || die "secret $name is not set in $SECRETS_FILE"
}

# Create or update a K8s object from a client-side dry run (idempotent, no value printed).
kapply() { kubectl apply -f - >/dev/null; }

ensure_ns() { kubectl get ns "$1" >/dev/null 2>&1 || kubectl create ns "$1" >/dev/null; }

# Update NAME=value in secrets.env (value never printed) and refresh the backup secrets.env.bak.
save_secret() {
  local name="$1" value="$2" tmp
  tmp="$(mktemp)"
  grep -v "^${name}=" "$SECRETS_FILE" > "$tmp" || true
  printf '%s=%s\n' "$name" "$value" >> "$tmp"
  cat "$tmp" > "$SECRETS_FILE"; rm -f "$tmp"
  cp "$SECRETS_FILE" "$SECRETS_FILE.bak"
  export "$name=$value"
}

# Reload Jenkins Configuration as Code (after secret files changed).
jenkins_casc_reload() {
  local c cr
  c="$(mktemp)"
  cr="$(curl -s -c "$c" -u "admin:$JENKINS_ADMIN_PASSWORD" http://localhost:9000/crumbIssuer/api/json | jq -r '.crumbRequestField+":"+.crumb')"
  curl -sf -b "$c" -u "admin:$JENKINS_ADMIN_PASSWORD" -H "$cr" -X POST http://localhost:9000/manage/configuration-as-code/reload >/dev/null \
    && log "jenkins: JCasC reloaded"
  rm -f "$c"
}
