#!/usr/bin/env bash
# DevOps tools (C1.5): prepares the secret files read by JCasC / compose, then starts
# Jenkins + socket proxy, SonarQube + Postgres, Nexus and the smee relay. Idempotent.
. "$(dirname "$0")/lib.sh"
load_secrets
require_secret JENKINS_ADMIN_PASSWORD

J="$SECRETS_DIR/jenkins"
mkdir -p "$J/secrets" "$J/casc-extra"

# Generated once, persisted in secrets.env (never printed)
gen_once() {
  local name="$1"
  if [ -z "${!name:-}" ]; then
    printf '%s=%s\n' "$name" "$(openssl rand -base64 24 | tr -d '/+=' | head -c 28)" >> "$SECRETS_FILE"
    load_secrets
  fi
}
gen_once SONAR_DB_PASSWORD
gen_once SONAR_WEBHOOK_SECRET
gen_once NEXUS_CI_PASSWORD

# One file per secret, as expected by the JCasC "docker secrets" source (/run/secrets/<name>).
put() { printf '%s' "$2" > "$J/secrets/$1"; }
put jenkins-admin-password "$JENKINS_ADMIN_PASSWORD"
put dockerhub-user         "${DOCKERHUB_USER:-sab4r}"
put dockerhub-token        "${DOCKERHUB_TOKEN:-missing}"
put sonar-db-password      "$SONAR_DB_PASSWORD"
put sonar-webhook-secret   "$SONAR_WEBHOOK_SECRET"
put nexus-ci-password      "$NEXUS_CI_PASSWORD"
put nvd-api-key            "${NVD_API_KEY:-none}"
put sonar-token            "${SONAR_TOKEN:-pending}"
put argocd-token           "${ARGOCD_JENKINS_TOKEN:-pending}"
put wso2-admin-password    "${WSO2_ADMIN_PASSWORD:-pending}"
[ -s "$J/secrets/kubeconfig" ] || put kubeconfig "# pending: scripts/05-k8s-access.sh"
printf 'SONAR_JDBC_PASSWORD=%s\n' "$SONAR_DB_PASSWORD" > "$J/sonar-db.env"

# smee channel for the GitHub webhook relay (created once)
if [ -z "${SMEE_URL:-}" ]; then
  SMEE_URL="$(curl -sI https://smee.io/new | awk 'tolower($1)=="location:"{print $2}' | tr -d '\r')"
  [ -n "$SMEE_URL" ] || die "could not create a smee.io channel"
  printf 'SMEE_URL=%s\n' "$SMEE_URL" >> "$SECRETS_FILE"
fi
printf 'SMEE_URL=%s\n' "$SMEE_URL" > "$J/smee.env"

# GitHub credential: GitHub App when its key exists, otherwise documented degraded mode
# (gh CLI token of the owner, same id so Jenkinsfiles do not change). See docs/A-FAIRE-PAR-SABER.md.
if [ -n "${GITHUB_APP_ID:-}" ] && [ -f "$SECRETS_DIR/github-app-jenkins.pkcs8.pem" ]; then
  cp "$SECRETS_DIR/github-app-jenkins.pkcs8.pem" "$J/secrets/github-app-key"
  cat > "$J/casc-extra/github.yaml" <<EOF
credentials:
  system:
    domainCredentials:
      - credentials:
          - gitHubApp:
              scope: GLOBAL
              id: github-app-jenkins
              description: "GitHub App apim-gitops-jenkins (checks, PR status, push)"
              appID: "$GITHUB_APP_ID"
              privateKey: "\${github-app-key}"
              owner: "Sab4r"
          - gitHubApp:
              scope: GLOBAL
              id: github-credentials
              description: "Same GitHub App, id kept for the Update Helm stage"
              appID: "$GITHUB_APP_ID"
              privateKey: "\${github-app-key}"
              owner: "Sab4r"
EOF
  log "GitHub credential: GitHub App $GITHUB_APP_ID"
else
  put github-user  "Sab4r"
  put github-token "$(gh auth token)"
  cat > "$J/casc-extra/github.yaml" <<'EOF'
# DEGRADED MODE: GitHub App not created yet -> owner's gh token (no GitHub Checks API).
credentials:
  system:
    domainCredentials:
      - credentials:
          - usernamePassword:
              scope: GLOBAL
              id: github-app-jenkins
              description: "DEGRADED: gh token of Sab4r until the GitHub App exists"
              username: "${github-user}"
              password: "${github-token}"
          - usernamePassword:
              scope: GLOBAL
              id: github-credentials
              description: "DEGRADED: gh token of Sab4r until the GitHub App exists"
              username: "${github-user}"
              password: "${github-token}"
EOF
  log "GitHub credential: degraded mode (gh token) — GitHub App pending"
fi
chmod 600 "$J"/secrets/* 2>/dev/null || true

# Compose needs a path Docker Desktop understands (C:/... on Windows, unchanged on Linux)
SECRETS_PATH="$SECRETS_DIR"
command -v cygpath >/dev/null 2>&1 && SECRETS_PATH="$(cygpath -m "$SECRETS_DIR")"
printf 'APIM_SECRETS_DIR=%s\nMINIKUBE_PROFILE=%s\n' "$SECRETS_PATH" "$MINIKUBE_PROFILE" > "$DOCS_DIR/tools/.env"

log "starting tool stack"
docker compose -f "$DOCS_DIR/tools/docker-compose.tools.yml" --env-file "$DOCS_DIR/tools/.env" up -d --build
docker compose -f "$DOCS_DIR/tools/docker-compose.tools.yml" --env-file "$DOCS_DIR/tools/.env" ps

log "waiting for Jenkins"
for _ in $(seq 1 60); do
  code="$(curl -s -o /dev/null -w '%{http_code}' http://localhost:9000/login || true)"
  [ "$code" = 200 ] && break; sleep 5
done
[ "$code" = 200 ] || die "Jenkins not ready (HTTP $code)"
log "Jenkins up: http://localhost:9000 (admin / JENKINS_ADMIN_PASSWORD)"

jenkins_casc_reload
