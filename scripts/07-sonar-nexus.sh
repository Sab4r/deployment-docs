#!/usr/bin/env bash
# SonarQube + Nexus configured by REST API only (C1.5). Idempotent; no value is printed.
#  Sonar : admin password, global analysis token for Jenkins, webhook -> Jenkins /sonarqube-webhook/
#  Nexus : EULA (CE), admin password, anonymous access off, helm-hosted repo, role+user ci-deployer
. "$(dirname "$0")/lib.sh"
load_secrets
require_secret SONAR_ADMIN_PASSWORD; require_secret NEXUS_ADMIN_PASSWORD; require_secret NEXUS_CI_PASSWORD
require_secret SONAR_WEBHOOK_SECRET
SONAR="${SONAR_URL:-http://localhost:9002}"
NEXUS="${NEXUS_URL:-http://localhost:8082}"
J="$SECRETS_DIR/jenkins/secrets"

save_env() { sed -i "/^$1=/d" "$SECRETS_FILE"; printf '%s=%s\n' "$1" "$2" >> "$SECRETS_FILE"; }

# ---------------------------------------------------------------- SonarQube
log "waiting for SonarQube"
for _ in $(seq 1 90); do
  st="$(curl -s "$SONAR/api/system/status" | jq -r .status 2>/dev/null || true)"
  [ "$st" = UP ] && break; sleep 5
done
[ "$st" = UP ] || die "SonarQube not UP ($st)"

if curl -s -o /dev/null -w '%{http_code}' -u admin:admin "$SONAR/api/authentication/validate" | grep -q 200 \
   && [ "$(curl -s -u admin:admin "$SONAR/api/authentication/validate" | jq -r .valid)" = true ]; then
  curl -sf -u admin:admin -X POST "$SONAR/api/users/change_password" \
    --data-urlencode login=admin --data-urlencode previousPassword=admin \
    --data-urlencode "password=$SONAR_ADMIN_PASSWORD" >/dev/null
  log "sonar: default admin password replaced"
fi
SA=(-u "admin:$SONAR_ADMIN_PASSWORD")
[ "$(curl -s "${SA[@]}" "$SONAR/api/authentication/validate" | jq -r .valid)" = true ] || die "sonar admin login failed"
curl -sf "${SA[@]}" -X POST "$SONAR/api/settings/set" -d key=sonar.forceAuthentication -d value=true >/dev/null
# SonarQube >= 26 rejects webhooks to private addresses (SSRF guard). Jenkins lives on the internal
# docker network "jenkins", so the guard is relaxed for this local, non-exposed instance only.
curl -sf "${SA[@]}" -X POST "$SONAR/api/settings/set" -d key=sonar.validateWebhooks -d value=false >/dev/null

if [ -z "${SONAR_TOKEN:-}" ]; then
  curl -s "${SA[@]}" -X POST "$SONAR/api/user_tokens/revoke" -d name=jenkins >/dev/null || true
  SONAR_TOKEN="$(curl -sf "${SA[@]}" -X POST "$SONAR/api/user_tokens/generate" \
      -d name=jenkins -d type=GLOBAL_ANALYSIS_TOKEN | jq -r .token)"
  save_env SONAR_TOKEN "$SONAR_TOKEN"
  log "sonar: analysis token generated"
fi
printf '%s' "$SONAR_TOKEN" > "$J/sonar-token"

if ! curl -s "${SA[@]}" "$SONAR/api/webhooks/list" | jq -e '.webhooks[] | select(.name=="jenkins")' >/dev/null; then
  curl -sf "${SA[@]}" -X POST "$SONAR/api/webhooks/create" -d name=jenkins \
    --data-urlencode url=http://jenkins:8080/sonarqube-webhook/ \
    --data-urlencode "secret=$SONAR_WEBHOOK_SECRET" >/dev/null
  log "sonar: webhook -> jenkins created"
fi

# ---------------------------------------------------------------- Nexus
log "waiting for Nexus"
for _ in $(seq 1 120); do
  code="$(curl -s -o /dev/null -w '%{http_code}' "$NEXUS/service/rest/v1/status" || true)"
  [ "$code" = 200 ] && break; sleep 5
done
[ "$code" = 200 ] || die "Nexus not ready (HTTP $code)"

NA=(-u "admin:$NEXUS_ADMIN_PASSWORD")
# Nexus locks the account (HTTP 429) after failed logins: wait it out with ONE attempt per minute.
for _ in $(seq 1 30); do
  code="$(curl -s -o /dev/null -w '%{http_code}' "${NA[@]}" "$NEXUS/service/rest/v1/status/check")"
  [ "$code" = 429 ] || break
  log "nexus: login rate-limited (429), waiting 60 s"; sleep 60
done
if [ "$code" != 200 ]; then
  NEXUS_CID="$(docker compose -f "$DOCS_DIR/tools/docker-compose.tools.yml" --env-file "$DOCS_DIR/tools/.env" ps -q nexus)"
  # MSYS_NO_PATHCONV only around the in-container path (Git Bash would rewrite /nexus-data)
  INIT="$(MSYS_NO_PATHCONV=1 docker exec "$NEXUS_CID" cat /nexus-data/admin.password 2>/dev/null || true)"
  [ -n "$INIT" ] || die "nexus: neither the admin password nor admin.password works"
  curl -sf -u "admin:$INIT" -X PUT -H 'Content-Type: text/plain' --data-binary "$NEXUS_ADMIN_PASSWORD" \
    "$NEXUS/service/rest/v1/security/users/admin/change-password" >/dev/null
  log "nexus: initial admin password replaced"
fi

# Community Edition EULA (required before using the API on recent versions)
EULA="$(curl -s "${NA[@]}" "$NEXUS/service/rest/v1/system/eula" || true)"
if echo "$EULA" | jq -e '.accepted == false' >/dev/null 2>&1; then
  echo "$EULA" | jq '.accepted = true' | curl -sf "${NA[@]}" -X POST -H 'Content-Type: application/json' \
    -d @- "$NEXUS/service/rest/v1/system/eula" >/dev/null && log "nexus: CE EULA accepted"
fi

curl -sf "${NA[@]}" -X PUT -H 'Content-Type: application/json' \
  -d '{"enabled":false,"userId":"anonymous","realmName":"NexusAuthorizingRealm"}' \
  "$NEXUS/service/rest/v1/security/anonymous" >/dev/null
log "nexus: anonymous access disabled"

if [ "$(curl -s -o /dev/null -w '%{http_code}' "${NA[@]}" "$NEXUS/service/rest/v1/repositories/helm-hosted")" != 200 ]; then
  curl -sf "${NA[@]}" -X POST -H 'Content-Type: application/json' "$NEXUS/service/rest/v1/repositories/helm/hosted" -d '{
    "name":"helm-hosted","online":true,
    "storage":{"blobStoreName":"default","strictContentTypeValidation":true,"writePolicy":"allow_once"}}' >/dev/null
  log "nexus: helm-hosted created"
fi
curl -s "${NA[@]}" "$NEXUS/service/rest/v1/repositories" | jq -r '.[] | "  repo \(.name) (\(.format)/\(.type))"'

ROLE='{"id":"ci-deployer","name":"ci-deployer","description":"CI publication (maven + helm)","privileges":[
  "nx-repository-view-maven2-maven-releases-*","nx-repository-view-maven2-maven-snapshots-*",
  "nx-repository-view-maven2-maven-public-read","nx-repository-view-maven2-maven-public-browse",
  "nx-repository-view-helm-helm-hosted-*"],"roles":[]}'
if [ "$(curl -s -o /dev/null -w '%{http_code}' "${NA[@]}" "$NEXUS/service/rest/v1/security/roles/ci-deployer")" = 200 ]; then
  curl -sf "${NA[@]}" -X PUT -H 'Content-Type: application/json' -d "$ROLE" "$NEXUS/service/rest/v1/security/roles/ci-deployer" >/dev/null
else
  curl -sf "${NA[@]}" -X POST -H 'Content-Type: application/json' -d "$ROLE" "$NEXUS/service/rest/v1/security/roles" >/dev/null
fi
if ! curl -s "${NA[@]}" "$NEXUS/service/rest/v1/security/users?userId=ci-deployer" | jq -e '.[] | select(.userId=="ci-deployer")' >/dev/null; then
  jq -n --arg p "$NEXUS_CI_PASSWORD" '{userId:"ci-deployer",firstName:"CI",lastName:"Deployer",
     emailAddress:"ci-deployer@localhost",password:$p,status:"active",roles:["ci-deployer"]}' \
  | curl -sf "${NA[@]}" -X POST -H 'Content-Type: application/json' -d @- "$NEXUS/service/rest/v1/security/users" >/dev/null
  log "nexus: user ci-deployer created"
else
  curl -sf "${NA[@]}" -X PUT -H 'Content-Type: text/plain' --data-binary "$NEXUS_CI_PASSWORD" \
    "$NEXUS/service/rest/v1/security/users/ci-deployer/change-password" >/dev/null
fi

# Reload JCasC so Jenkins picks up the Sonar token
jenkins_casc_reload
