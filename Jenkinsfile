pipeline {
    agent {
        label 'docker-agent'
    }

    parameters {
        booleanParam(
            name: 'INCREMENT_MAJOR',
            defaultValue: false,
            description: '☑️ Major release: 1.0.0 → 2.0.0.commit (breaking/production milestone)'
        )
        booleanParam(
            name: 'INCREMENT_MINOR',
            defaultValue: false,
            description: '☑️ Minor release: 1.0.0 → 1.1.0.commit (new feature)'
        )
        booleanParam(
            name: 'INCREMENT_PATCH',
            defaultValue: false,
            description: '☑️ Patch release: 1.0.0 → 1.0.1.commit (bug fix)'
        )
        string(
            name: 'CORE_VERSION',
            defaultValue: '',
            description: 'Enter Core chart version (e.g., 0.1.38). Leave empty to keep current.'
        )
        string(
            name: 'WEBUI_VERSION',
            defaultValue: '',
            description: 'Enter WebUI chart version (e.g., 0.1.8). Leave empty to keep current.'
        )
        string(
            name: 'KEYCLOAK_VERSION',
            defaultValue: '',
            description: 'Enter Keycloak chart version (e.g., 0.1.28). Leave empty to keep current.'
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
        CHART_NAME     = 'pam-charts'
        HELM_CHART_DIR = '.'
        DIST_DIR       = './dist'

        DOCKER_CREDENTIALS  = 'docker-registry'
        GIT_SSH_CREDENTIALS = 'github-ssh-chart'
    }

    stages {

        stage('Checkout') {
            steps {
                echo 'Cloning repository...'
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

        stage('Compute Versions') {
            steps {
                script {
                    // ── Umbrella version ──
                    def umbrellaVersion = sh(
                        script: 'grep "^version:" Chart.yaml | awk \'{print $2}\'',
                        returnStdout: true
                    ).trim()

                    echo "Current Umbrella version (raw): ${umbrellaVersion}"

                    // Strip commit suffix: "1.0.1.a7a5160" → "1.0.1"
                    def cleanVersion = umbrellaVersion.replaceAll(/\.[a-z0-9]*$/, '')
                    echo "Clean version for parsing: ${cleanVersion}"

                    def parts = cleanVersion.tokenize('.')
                    def major = parts[0]
                    def minor = parts[1]
                    def patch = parts[2]

                    if (params.INCREMENT_MAJOR) {
                        major = (major.toInteger() + 1).toString()
                        minor = '0'
                        patch = '0'
                        echo "🔼 MAJOR release: ${major}.0.0"
                    }
                    if (params.INCREMENT_MINOR) {
                        minor = (minor.toInteger() + 1).toString()
                        patch = '0'
                        echo "🔼 MINOR release: ${major}.${minor}.0"
                    }
                    if (params.INCREMENT_PATCH) {
                        patch = (patch.toInteger() + 1).toString()
                        echo "🔼 PATCH release: ${major}.${minor}.${patch}"
                    }
                    if (!params.INCREMENT_MAJOR && !params.INCREMENT_MINOR && !params.INCREMENT_PATCH) {
                        echo "⏸️ No increment selected — keeping version: ${major}.${minor}.${patch}"
                    }

                    env.UMBRELLA_VERSION = "${major}.${minor}.${patch}"
                    env.FULL_VERSION = "${env.UMBRELLA_VERSION}.${env.GIT_COMMIT_SHORT}"

                    echo "✅ Umbrella base: ${env.UMBRELLA_VERSION}"
                    echo "✅ Full version: ${env.FULL_VERSION}"

                    // ── Sub-chart versions ──
                    def currentCore = sh(
                        script: 'grep -A1 "name: core-chart" Chart.yaml | grep "version:" | awk \'{print $2}\'',
                        returnStdout: true
                    ).trim()
                    def currentWebui = sh(
                        script: 'grep -A1 "name: pam-webui" Chart.yaml | grep "version:" | awk \'{print $2}\'',
                        returnStdout: true
                    ).trim()
                    def currentKeycloak = sh(
                        script: 'grep -A1 "name: keycloak" Chart.yaml | grep "version:" | awk \'{print $2}\'',
                        returnStdout: true
                    ).trim()

                    echo "Current Core: ${currentCore}"
                    echo "Current WebUI: ${currentWebui}"
                    echo "Current Keycloak: ${currentKeycloak}"

                    env.CORE_VERSION = params.CORE_VERSION?.trim() ? params.CORE_VERSION.trim() : currentCore
                    env.WEBUI_VERSION = params.WEBUI_VERSION?.trim() ? params.WEBUI_VERSION.trim() : currentWebui
                    env.KEYCLOAK_VERSION = params.KEYCLOAK_VERSION?.trim() ? params.KEYCLOAK_VERSION.trim() : currentKeycloak

                    echo "VERSION UPDATE SUMMARY"
                    echo "Core:     ${currentCore} -> ${env.CORE_VERSION}"
                    echo "WebUI:    ${currentWebui} -> ${env.WEBUI_VERSION}"
                    echo "Keycloak: ${currentKeycloak} -> ${env.KEYCLOAK_VERSION}"
                    echo "Umbrella: ${umbrellaVersion} -> ${env.FULL_VERSION}"
                }
            }
        }

        stage('Update Chart.yaml') {
            steps {
                script {
                    echo "Updating Chart.yaml..."

                    // Umbrella version + appVersion
                    sh """
                        sed -i 's/^version:.*/version: ${env.FULL_VERSION}/' Chart.yaml
                        sed -i 's/^appVersion:.*/appVersion: "${env.UMBRELLA_VERSION}"/' Chart.yaml
                    """

                    // Sub-chart dependencies
                    sh """
                        sed -i '/name: core-chart/,/repository:/s/version:.*/version: ${env.CORE_VERSION}/' Chart.yaml
                    """

                    sh """
                        sed -i '/name: pam-webui/,/repository:/s/version:.*/version: ${env.WEBUI_VERSION}/' Chart.yaml
                    """

                    sh """
                        sed -i '/name: keycloak/,/repository:/s/version:.*/version: ${env.KEYCLOAK_VERSION}/' Chart.yaml
                    """

                    echo "=== Updated Chart.yaml ==="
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

                    if (hasChanges == "changed") {
                        echo "Changes detected, committing..."

                        sh """
                            git config user.email "jenkins@pam.local"
                            git config user.name "Jenkins CI"
                            mkdir -p ~/.ssh
                            ssh-keyscan -H github.com >> ~/.ssh/known_hosts 2>/dev/null || true
                        """

                        sshagent(credentials: ['github-ssh-core']) {
                            sh """
                                git remote set-url origin git@github.com:Infosoft-PAM/charts.git
                                git add Chart.yaml
                                git commit -m "Updated version ${env.FULL_VERSION} [ci skip]"
                                git push origin HEAD:${env.BRANCH_NAME}
                            """
                        }
                    } else {
                        echo "No changes to commit"
                    }
                }
            }
        }

        stage('Verify Environment') {
            steps {
                sh '''
                    echo "=== Environment Check ==="
                    helm version
                    docker --version
                    echo "========================"
                '''
            }
        }

        stage('Helm Dependency Update') {
            steps {
                echo 'Updating Helm dependencies...'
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
                echo 'Linting umbrella chart...'
                sh 'helm lint . --strict'
            }
        }

        stage('Helm Package') {
            steps {
                echo 'Packaging umbrella chart...'
                sh """
                    mkdir -p ${DIST_DIR}
                    helm package . -d ${DIST_DIR}
                """
            }
        }

        stage('Helm Push') {
            steps {
                echo 'Pushing umbrella chart to OCI registry...'

                script {
                    env.PACKAGE_NAME = sh(
                        script: "ls ${DIST_DIR}/*.tgz | head -1",
                        returnStdout: true
                    ).trim()
                }

                withCredentials([usernamePassword(
                    credentialsId: "${DOCKER_CREDENTIALS}",
                    usernameVariable: 'DOCKER_USER',
                    passwordVariable: 'DOCKER_PASS'
                )]) {
                    sh """
                        echo "\$DOCKER_PASS" | helm registry login ${IMAGE_REGISTRY} -u "\$DOCKER_USER" --password-stdin
                        helm push ${env.PACKAGE_NAME} ${OCI_REPO}
                        helm registry logout ${IMAGE_REGISTRY}
                    """
                }
            }
        }
    }

    post {
        always {
            echo 'Cleaning up...'
            cleanWs()
            sh '''
                docker system prune -f || true
            '''
        }
        success {
            echo 'UMBRELLA CHART PUBLISHED SUCCESSFULLY'
            echo "Core:     ${env.CORE_VERSION}"
            echo "WebUI:    ${env.WEBUI_VERSION}"
            echo "Keycloak: ${env.KEYCLOAK_VERSION}"
            echo "Umbrella: ${env.FULL_VERSION}"
        }
        failure {
            echo 'Pipeline failed!'
        }
    }
}
