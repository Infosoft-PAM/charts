pipeline {
    agent {
        label 'docker-agent'
    }

    parameters {
        string(
            name: 'CORE_VERSION',
            defaultValue: '',
            description: 'Core chart version (e.g., 1.0.0-h.3.a1b2c3d). Leave empty to fetch latest from core repo.'
        )
        string(
            name: 'WEBUI_VERSION',
            defaultValue: '',
            description: 'WebUI chart version (e.g., 1.0.0-h.2.b2c3d4e). Leave empty to fetch latest from webui repo.'
        )
        string(
            name: 'KEYCLOAK_VERSION',
            defaultValue: '',
            description: 'Keycloak chart version (e.g., 1.0.0-h.1.c3d4e5f). Leave empty to fetch latest from keycloak repo.'
        )
    }

    options {
        disableConcurrentBuilds()
        timeout(time: 15, unit: 'MINUTES')
        buildDiscarder(logRotator(numToKeepStr: '10'))
    }

    environment {
        DOCKER_USER    = 'amitbbd'
        IMAGE_REGISTRY = 'registry-1.docker.io'
        OCI_REPO       = 'oci://registry-1.docker.io/amitbbd'
        DIST_DIR       = './dist'

        DOCKER_CREDENTIALS  = 'docker-registry'
        GIT_SSH_CREDENTIALS = 'github-ssh-chart'
    }

    stages {

        stage('Checkout') {
            steps {
                echo '📥 Cloning repository...'
                checkout scm

                script {
                    env.GIT_COMMIT_SHORT = sh(
                        script: 'git rev-parse --short HEAD',
                        returnStdout: true
                    ).trim()
                    echo "Git commit: ${env.GIT_COMMIT_SHORT}"
                }
            }
        }

        stage('Compute Version') {
            steps {
                script {
                    // ── Read current umbrella version ──
                    def currentVersion = sh(
                        script: 'grep "^version:" Chart.yaml | awk \'{print $2}\'',
                        returnStdout: true
                    ).trim()
                    def baseVersion = sh(
                        script: 'grep "^appVersion:" Chart.yaml | awk \'{print $2}\' | tr -d \'"\'',
                        returnStdout: true
                    ).trim()

                    echo "📋 Current version: ${currentVersion}"
                    echo "📋 Base version (appVersion): ${baseVersion}"

                    // ── Extract build counter ──
                    def counter = 0
                    def m = (currentVersion =~ /-h\.(\d+)\./)
                    if (m.find()) {
                        counter = m.group(1).toInteger()
                    }
                    def newCounter = counter + 1

                    env.CHART_VERSION = "${baseVersion}-h.${newCounter}.${env.GIT_COMMIT_SHORT}"
                    env.FULL_VERSION  = "${baseVersion}.${newCounter}.${env.GIT_COMMIT_SHORT}"

                    echo "🔢 Build counter: ${counter} → ${newCounter}"
                    echo "✅ CHART_VERSION: ${env.CHART_VERSION}"
                    echo "✅ FULL_VERSION:  ${env.FULL_VERSION}"
                }
            }
        }

        stage('Fetch Sub-chart Versions') {
            steps {
                script {
                    echo '🔍 Resolving sub-chart versions...'

                    // Read current versions from umbrella Chart.yaml
                    def currentCore = sh(script: 'grep -A1 "name: core-chart" Chart.yaml | grep "version:" | awk \'{print $2}\'', returnStdout: true).trim()
                    def currentWebui = sh(script: 'grep -A1 "name: pam-webui" Chart.yaml | grep "version:" | awk \'{print $2}\'', returnStdout: true).trim()
                    def currentKeycloak = sh(script: 'grep -A1 "name: keycloak" Chart.yaml | grep "version:" | awk \'{print $2}\'', returnStdout: true).trim()

                    echo "Current in Chart.yaml — Core: ${currentCore}, WebUI: ${currentWebui}, Keycloak: ${currentKeycloak}"

                    // Each repo has its own default branch list and exact path inside the repo
                    def repos = [
                        [
                            key: 'CORE',
                            repo: 'Infosoft-PAM/core',
                            path: 'core_chart/Chart.yaml',
                            branches: ['develop', 'main']
                        ],
                        [
                            key: 'WEBUI',
                            repo: 'Infosoft-PAM/webui',
                            path: 'webui/helm/pam-webui/Chart.yaml',
                            branches: ['main', 'develop']
                        ],
                        [
                            key: 'KEYCLOAK',
                            repo: 'Infosoft-PAM/keycloak',
                            path: 'keycloak/Chart.yaml',
                            branches: ['main', 'develop']
                        ]
                    ]

                    withCredentials([usernamePassword(
                        credentialsId: 'Github-AMIT-PAT',
                        usernameVariable: 'GIT_USER',
                        passwordVariable: 'GIT_TOKEN'
                    )]) {
                        repos.each { r ->
                            def latest = ''
                            for (b in r.branches) {
                                def rawUrl = "https://raw.githubusercontent.com/${r.repo}/${b}/${r.path}"
                                def tmpFile = "/tmp/${r.key}_Chart.yaml"

                                // returnStatus=true prevents the pipeline from aborting on curl 404/22
                                def status = sh(
                                    script: 'curl -fsSL --max-time 10 -H "Authorization: token $GIT_TOKEN" "' + rawUrl + '" -o "' + tmpFile + '"',
                                    returnStatus: true
                                )

                                if (status == 0) {
                                    latest = sh(
                                        script: 'grep "^version:" "' + tmpFile + '" | awk \'{print $2}\'',
                                        returnStdout: true
                                    ).trim()
                                    echo "📦 ${r.key} from ${b}: ${latest}"
                                    break
                                } else {
                                    echo "⚠️ ${r.key} not found on ${b} (curl exit ${status}), trying next..."
                                }
                            }

                            sh 'rm -f /tmp/' + r.key + '_Chart.yaml || true'

                            if (!latest) {
                                error "❌ Could not fetch ${r.key} version from any branch: ${r.branches.join(', ')}"
                            }
                            env."LATEST_${r.key}" = latest
                        }
                    }

                    env.CORE_VERSION     = params.CORE_VERSION?.trim()     ? params.CORE_VERSION.trim()     : env.LATEST_CORE
                    env.WEBUI_VERSION    = params.WEBUI_VERSION?.trim()    ? params.WEBUI_VERSION.trim()    : env.LATEST_WEBUI
                    env.KEYCLOAK_VERSION = params.KEYCLOAK_VERSION?.trim() ? params.KEYCLOAK_VERSION.trim() : env.LATEST_KEYCLOAK

                    echo 'FINAL SUB-CHART VERSIONS'
                    echo "Core:     ${env.CORE_VERSION}"
                    echo "WebUI:    ${env.WEBUI_VERSION}"
                    echo "Keycloak: ${env.KEYCLOAK_VERSION}"
                }
            }
        }

        stage('Update Chart.yaml') {
            steps {
                script {
                    echo '📝 Updating Chart.yaml...'

                    sh """
                        sed -i 's/^version:.*/version: ${env.CHART_VERSION}/' Chart.yaml
                        sed -i 's/^appVersion:.*/appVersion: "${env.FULL_VERSION}"/' Chart.yaml
                        sed -i '/name: core-chart/,/repository:/s/version:.*/version: ${env.CORE_VERSION}/' Chart.yaml
                        sed -i '/name: pam-webui/,/repository:/s/version:.*/version: ${env.WEBUI_VERSION}/' Chart.yaml
                        sed -i '/name: keycloak/,/repository:/s/version:.*/version: ${env.KEYCLOAK_VERSION}/' Chart.yaml
                    """

                    echo '=== Updated Chart.yaml ==='
                    sh 'cat Chart.yaml'
                }
            }
        }

        stage('Commit & Push') {
            steps {
                script {
                    def hasChanges = sh(
                        script: 'git diff --quiet Chart.yaml || echo "changed"',
                        returnStdout: true
                    ).trim()

                    if (hasChanges == 'changed') {
                        echo '📤 Committing version bump...'

                        sh '''
                            git config user.email "jenkins@pam.local"
                            git config user.name "Jenkins CI"
                            mkdir -p ~/.ssh
                            ssh-keyscan -H github.com >> ~/.ssh/known_hosts 2>/dev/null || true
                        '''

                        def targetBranch = env.BRANCH_NAME ?: 'main'

                        sshagent(credentials: ['github-ssh-chart']) {
                            sh """
                                git remote set-url origin git@github.com:Infosoft-PAM/chart.git
                                git add Chart.yaml
                                git commit -m "Updated version to ${env.FULL_VERSION} [Jenkins]"
                                git push origin HEAD:${targetBranch}
                            """
                        }
                    } else {
                        echo '⏸️ No changes to commit'
                    }
                }
            }
        }

        stage('Helm Dependency Update') {
            steps {
                echo '🔄 Updating Helm dependencies...'
                withCredentials([usernamePassword(
                    credentialsId: "${DOCKER_CREDENTIALS}",
                    usernameVariable: 'DOCKER_USER',
                    passwordVariable: 'DOCKER_PASS'
                )]) {
                    sh '''
                        echo "$DOCKER_PASS" | helm registry login registry-1.docker.io -u "$DOCKER_USER" --password-stdin
                        helm dependency update
                        helm registry logout registry-1.docker.io
                    '''
                }
            }
        }

        stage('Helm Lint') {
            steps {
                echo '🔍 Linting umbrella chart...'
                sh 'helm lint . --strict'
            }
        }

        stage('Helm Package') {
            steps {
                echo '📦 Packaging umbrella chart...'
                sh '''
                    mkdir -p "$DIST_DIR"
                    helm package . -d "$DIST_DIR"
                '''
            }
        }

        stage('Helm Push') {
            steps {
                echo '🚀 Pushing to OCI registry...'

                script {
                    env.PACKAGE_NAME = sh(
                        script: 'ls "$DIST_DIR"/*.tgz | head -1',
                        returnStdout: true
                    ).trim()
                }

                withCredentials([usernamePassword(
                    credentialsId: "${DOCKER_CREDENTIALS}",
                    usernameVariable: 'DOCKER_USER',
                    passwordVariable: 'DOCKER_PASS'
                )]) {
                    sh '''
                        echo "$DOCKER_PASS" | helm registry login "$IMAGE_REGISTRY" -u "$DOCKER_USER" --password-stdin
                        helm push "$PACKAGE_NAME" "$OCI_REPO"
                        helm registry logout "$IMAGE_REGISTRY"
                    '''
                }
            }
        }
    }

    post {
        always {
            echo '🧹 Cleaning up...'
            cleanWs()
            sh 'docker system prune -f || true'
        }
        success {
            echo '✅ Umbrella chart published successfully!'
            echo "Version:  ${env.CHART_VERSION}"
            echo "Core:     ${env.CORE_VERSION}"
            echo "WebUI:    ${env.WEBUI_VERSION}"
            echo "Keycloak: ${env.KEYCLOAK_VERSION}"
        }
        failure {
            echo '❌ Pipeline failed!'
        }
    }
}
