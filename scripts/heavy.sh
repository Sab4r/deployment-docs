#!/usr/bin/env bash
# "One heavy process at a time" guard for local work (docker image builds, integration tests).
#   scripts/heavy.sh run <label> -- <command...>
# 1. waits until Jenkins has no running build (no local build in parallel with a Jenkins build),
# 2. takes a host-wide lock (~/.apim-secrets/heavy.lock) so two local heavy jobs never overlap,
# 3. pauses SonarQube (+ its Postgres) and Nexus, runs the command, then always unpauses them.
# The Jenkins pipeline applies the same rule with the lockable resource "heavy" (see Jenkinsfile).
. "$(dirname "$0")/lib.sh"
load_secrets

PAUSABLE=(apim-tools-sonarqube-1 apim-tools-sonar-db-1 apim-tools-nexus-1)
LOCK="$SECRETS_DIR/heavy.lock"

jenkins_busy() {
  curl -s -u "admin:$JENKINS_ADMIN_PASSWORD" \
    'http://localhost:9000/computer/api/json?tree=busyExecutors' | jq -r '.busyExecutors // 0'
}

tools_pause()   { docker pause   "${PAUSABLE[@]}" >/dev/null 2>&1 || true; log "paused: ${PAUSABLE[*]}"; }
tools_unpause() { docker unpause "${PAUSABLE[@]}" >/dev/null 2>&1 || true; log "unpaused: ${PAUSABLE[*]}"; }

case "${1:-}" in
  run)
    label="${2:?label}"; shift 2; [ "${1:-}" = "--" ] && shift
    for _ in $(seq 1 360); do [ "$(jenkins_busy)" = 0 ] && break; log "Jenkins busy, waiting"; sleep 20; done
    [ "$(jenkins_busy)" = 0 ] || die "Jenkins still busy after 2 h"
    if ! mkdir "$LOCK" 2>/dev/null; then die "another heavy job holds $LOCK ($(cat "$LOCK/label" 2>/dev/null))"; fi
    echo "$label $(date -Is)" > "$LOCK/label"
    trap 'tools_unpause; rm -rf "$LOCK"' EXIT
    tools_pause
    log "heavy job '$label' started"
    "$@"
    ;;
  pause) tools_pause ;;
  unpause) tools_unpause ;;
  *) die "usage: heavy.sh run <label> -- <cmd...> | pause | unpause" ;;
esac
