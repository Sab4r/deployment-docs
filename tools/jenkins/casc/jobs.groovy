// Jobs as code (job-dsl, loaded by JCasC). Triggers come from the GitHub webhook (smee relay);
// the periodic scan is only a 1-day safety net, not the detection mechanism (E02).
String owner = 'Sab4r'

def multibranch = { String name, String repo, String script, String desc ->
    multibranchPipelineJob(name) {
        displayName(name)
        description(desc)
        branchSources {
            branchSource {
                source {
                    github {
                        id(repo)
                        repoOwner(owner)
                        repository(repo)
                        repositoryUrl("https://github.com/${owner}/${repo}")
                        configuredByUrl(true)
                        credentialsId('github-app-jenkins')
                        traits {
                            gitHubBranchDiscovery { strategyId(1) }          // branches not also filed as PRs
                            gitHubPullRequestDiscovery { strategyId(1) }     // PR merged with target
                            gitHubTagDiscovery()
                        }
                    }
                }
                buildStrategies {
                    buildRegularBranches()
                    buildChangeRequests { ignoreTargetOnlyChanges(true); ignoreUntrustedChanges(false) }
                }
            }
        }
        factory { workflowBranchProjectFactory { scriptPath(script) } }
        orphanedItemStrategy { discardOldItems { numToKeep(10) } }
        triggers { periodicFolderTrigger { interval('1d') } }
    }
}

multibranch('wso2-apim-app', 'wso2-apim-app', 'Jenkinsfile',
            'Build pipeline: tests, quality, security, image, Nexus, GitOps update (wso2-apim-app/Jenkinsfile)')
multibranch('wso2-apim-helm', 'wso2-apim-helm', 'Jenkinsfile',
            'Chart pipeline: helm lint + helm-unittest (+ trivy config)')

folder('gitflow') { description('Gitflow automation (ci-app-pipelines): release, production, hotfix') }
['release', 'production', 'hotfix'].each { flow ->
    pipelineJob("gitflow/${flow}") {
        description("Jenkinsfile.${flow} from ${owner}/ci-app-pipelines (manual, parameterised)")
        definition {
            cpsScm {
                scm {
                    git {
                        remote {
                            url("https://github.com/${owner}/ci-app-pipelines.git")
                            credentials('github-app-jenkins')
                        }
                        branches('*/main')
                    }
                }
                scriptPath("Jenkinsfile.${flow}")
                lightweight(true)
            }
        }
    }
}
