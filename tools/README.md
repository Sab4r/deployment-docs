# Outils DevOps locaux (Jenkins, SonarQube, Nexus, smee)

Pile Docker décrite dans `docker-compose.tools.yml`, démarrée par `../scripts/04-tools.sh` puis configurée par
`../scripts/07-sonar-nexus.sh`. Aucune valeur secrète n'est versionnée : les scripts lisent
`~/.apim-secrets/secrets.env` (sauvegarde `secrets.env.bak`) et écrivent les fichiers montés en lecture seule.

| Service | URL | Rôle |
|---|---|---|
| Jenkins (as code) | http://localhost:9000 | CI/CD ; plugins + CLI dans `jenkins/Dockerfile`, configuration dans `jenkins/casc/` |
| docker-socket-proxy | (interne) | accès Docker limité pour Jenkins (pas de socket monté dans Jenkins) |
| SonarQube 26.11 + Postgres 16 | http://localhost:9002 | qualité (E06), Quality Gate via webhook signé |
| Nexus 3.98.3 | http://localhost:8082 | artéfacts Maven (snapshot/release) et chart Helm (`helm-hosted`) (E07) |
| smee-client | (interne) | relais des webhooks GitHub vers `http://jenkins:8080/github-webhook/` (Jenkins n'est pas exposé) |

## Jenkins as code
- `jenkins/casc/jenkins.yaml` : sécurité, credentials (placeholders `${…}` résolus depuis `/run/secrets/<nom>`),
  serveur SonarQube, `settings.xml` Maven (Config File Provider `nexus-maven-settings`).
- `jenkins/casc/jobs.groovy` (job-dsl) : multibranch `wso2-apim-app` et `wso2-apim-helm`, dossier `gitflow/`.
- La credential GitHub (App) est générée dans `~/.apim-secrets/jenkins/casc-extra/github.yaml` par `04-tools.sh`.
- Jenkins rejoint aussi le réseau Docker du profil Minikube (`apim`) pour joindre l'API Kubernetes et Argo CD (NodePort 30080).

## GitHub App (flux manifest)
`node github-app/callback-server.mjs` puis ouvrir http://localhost:9011/ : le propriétaire clique « Create GitHub App »,
le serveur échange le code, stocke la clé (PEM + PKCS#8) dans `~/.apim-secrets/` et redirige vers la page d'installation.

## Captures
`captures/` : Playwright (`capture.mjs`, `term2png.mjs`, `login.mjs`). Voir `../../wso2-apim-app/docs/captures/INDEX.md`.
