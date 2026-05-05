#!/bin/bash

# ==============================================================================
# quick_setup.sh - OCI-Native PAM Infrastructure Recovery Script
# ==============================================================================

# Exit immediately if a command exits with a non-zero status
set -e

# Logging helper with emojis
log() {
    echo -e "\n\033[1;34m$1\033[0m"
}

log "🚀 Starting PAM Infrastructure..."

# 1. Tooling Installation (Binaries only)
log "🛠️ Checking for required tooling..."

# Install kubectl if not present
if ! command -v kubectl &> /dev/null; then
    log "📥 Installing kubectl binary..."
    K8S_VERSION=$(curl -L -s https://dl.k8s.io/release/stable.txt)
    curl -LO "https://dl.k8s.io/release/${K8S_VERSION}/bin/linux/amd64/kubectl"
    chmod +x kubectl
    sudo mv kubectl /usr/local/bin/
    log "✅ kubectl binary installed."
else
    log "✔ kubectl is already available."
fi

# Install Helm if not present
if ! command -v helm &> /dev/null; then
    log "📥 Installing Helm binary..."
    # Fetch the latest Helm release tag
    HELM_VERSION=$(curl -s https://api.github.com/repos/helm/helm/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
    curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz" | tar -xz
    sudo mv linux-amd64/helm /usr/local/bin/
    rm -rf linux-amd64
    log "✅ Helm binary installed."
else
    log "✔ Helm is already available."
fi

# 2. User Inputs
log "⌨️ Please enter the configuration details:"
read -p "👤 DOCKER_USERNAME: " DOCKER_USERNAME
read -s -p "🔑 DOCKER_PASSWORD: " DOCKER_PASSWORD
echo "" # For newline after hidden password input
read -p "🌐 PAM_HOSTNAME: " PAM_HOSTNAME

# Define Repository Variable
MY_REPO="docker.io/$DOCKER_USERNAME"

# 3. Registry Login
log "🔐 Authenticating with Docker Hub OCI Registry..."
echo "$DOCKER_PASSWORD" | helm registry login registry-1.docker.io -u "$DOCKER_USERNAME" --password-stdin

# 4. Deployment (OCI-Native)

log "📦 Installing PAM Infrastructure..."
helm install pam-infra "oci://$MY_REPO/pam-charts" \
    --set global.hostname="$PAM_HOSTNAME" \
    --set cert-manager.enabled=true \
    --set envoy.enabled=true \
    --set cert-manager.image.repository="$MY_REPO/cert-manager-controller" \
    --set cert-manager.webhook.image.repository="$MY_REPO/cert-manager-webhook" \
    --set cert-manager.cainjector.image.repository="$MY_REPO/cert-manager-cainjector" \
    --set envoy-gateway.deployment.image="$MY_REPO/envoy-gateway" \
    --set envoy-gateway.proxy.image="$MY_REPO/envoy-proxy" \
    --namespace pam --create-namespace

log "✨ Setup completed! Your PAM infrastructure is being recovered. 🎉"
