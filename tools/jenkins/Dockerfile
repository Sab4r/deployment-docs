# Jenkins controller "as code": plugins + JCasC + the CLI tools the pipelines call.
# Builds run on the controller (no agents, see guide §10); docker goes through docker-socket-proxy.
FROM jenkins/jenkins:lts-jdk21

USER root
ARG TARGETARCH=amd64
ARG HELM_VERSION=v3.19.2
ARG HELM_UNITTEST_VERSION=v1.3.0
ARG KUBECTL_VERSION=v1.35.1
ARG ARGOCD_VERSION=v3.6.3
ARG TRIVY_VERSION=0.76.2
ARG GITLEAKS_VERSION=8.30.1
ARG SONAR_SCANNER_VERSION=8.5.0.16571
ARG DC_VERSION=12.1.0
ARG MAVEN_VERSION=3.9.9
ARG NODE_MAJOR=22

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates curl gnupg unzip jq xmlstarlet python3 git-lfs \
 && install -m 0755 -d /etc/apt/keyrings \
 && curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc \
 && echo "deb [arch=${TARGETARCH} signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian $(. /etc/os-release && echo $VERSION_CODENAME) stable" > /etc/apt/sources.list.d/docker.list \
 && curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash - \
 && apt-get install -y --no-install-recommends docker-ce-cli docker-buildx-plugin docker-compose-plugin nodejs \
 && rm -rf /var/lib/apt/lists/*

# helm (checksum verified) + kubectl (checksum verified) + argocd
RUN set -eux; cd /tmp; \
    curl -fsSLO https://get.helm.sh/helm-${HELM_VERSION}-linux-${TARGETARCH}.tar.gz; \
    curl -fsSL https://get.helm.sh/helm-${HELM_VERSION}-linux-${TARGETARCH}.tar.gz.sha256sum | sha256sum -c -; \
    tar -xzf helm-*.tar.gz && mv linux-${TARGETARCH}/helm /usr/local/bin/ && rm -rf helm-* linux-*; \
    curl -fsSLo /usr/local/bin/kubectl https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl; \
    echo "$(curl -fsSL https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl.sha256)  /usr/local/bin/kubectl" | sha256sum -c -; \
    chmod +x /usr/local/bin/kubectl; \
    curl -fsSLo /usr/local/bin/argocd https://github.com/argoproj/argo-cd/releases/download/${ARGOCD_VERSION}/argocd-linux-${TARGETARCH}; \
    chmod +x /usr/local/bin/argocd

# trivy, gitleaks (checksums from the release files)
RUN set -eux; cd /tmp; \
    curl -fsSLO https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz; \
    curl -fsSL https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}/trivy_${TRIVY_VERSION}_checksums.txt | grep " trivy_${TRIVY_VERSION}_Linux-64bit.tar.gz$" | sha256sum -c -; \
    tar -xzf trivy_*.tar.gz trivy && mv trivy /usr/local/bin/ && rm -f trivy_*; \
    curl -fsSLO https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz; \
    curl -fsSL https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}/gitleaks_${GITLEAKS_VERSION}_checksums.txt | grep " gitleaks_${GITLEAKS_VERSION}_linux_x64.tar.gz$" | sha256sum -c -; \
    tar -xzf gitleaks_*.tar.gz gitleaks && mv gitleaks /usr/local/bin/ && rm -f gitleaks_*

# sonar-scanner, OWASP Dependency-Check, Maven
RUN set -eux; cd /opt; \
    curl -fsSLo ss.zip https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-${SONAR_SCANNER_VERSION}-linux-x64.zip; \
    unzip -q ss.zip && rm ss.zip && ln -s /opt/sonar-scanner-${SONAR_SCANNER_VERSION}-linux-x64/bin/sonar-scanner /usr/local/bin/sonar-scanner; \
    curl -fsSLo dc.zip https://github.com/dependency-check/DependencyCheck/releases/download/v${DC_VERSION}/dependency-check-${DC_VERSION}-release.zip; \
    unzip -q dc.zip && rm dc.zip && ln -s /opt/dependency-check/bin/dependency-check.sh /usr/local/bin/dependency-check; \
    curl -fsSLo mvn.tgz https://archive.apache.org/dist/maven/maven-3/${MAVEN_VERSION}/binaries/apache-maven-${MAVEN_VERSION}-bin.tar.gz; \
    curl -fsSL https://archive.apache.org/dist/maven/maven-3/${MAVEN_VERSION}/binaries/apache-maven-${MAVEN_VERSION}-bin.tar.gz.sha512 | awk '{print $1"  mvn.tgz"}' | sha512sum -c -; \
    tar -xzf mvn.tgz && rm mvn.tgz && ln -s /opt/apache-maven-${MAVEN_VERSION}/bin/mvn /usr/local/bin/mvn; \
    mkdir -p /var/cache/dependency-check && chown jenkins:jenkins /var/cache/dependency-check /opt/dependency-check/data 2>/dev/null || true

RUN npm install -g newman@6 newman-reporter-junitfull@1 && npm cache clean --force

USER jenkins
RUN helm plugin install https://github.com/helm-unittest/helm-unittest.git --version ${HELM_UNITTEST_VERSION}

COPY --chown=jenkins:jenkins plugins.txt /usr/share/jenkins/ref/plugins.txt
RUN jenkins-plugin-cli --plugin-file /usr/share/jenkins/ref/plugins.txt

ENV JAVA_OPTS="-Djenkins.install.runSetupWizard=false -Xmx1536m" \
    CASC_JENKINS_CONFIG=/var/jenkins_casc
COPY --chown=jenkins:jenkins casc/ /var/jenkins_casc/
