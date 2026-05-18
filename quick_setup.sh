#!/bin/bash

# ==============================================================================
 # quick_setup.sh - OCI-Native PAM Infrastructure Script (k3s)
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

# Install k3s if not present (bundles kubectl)
 if ! command -v k3s &> /dev/null; then
 log "📥 Installing k3s..."
 curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC='--disable traefik' sh -
 log "✅ k3s installed."
 else
 log "✔️ k3s is already available."
 fi

# Configure kubeconfig for k3s
 log "🔧 Configuring kubeconfig..."
 mkdir -p ~/.kube
 sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
 sudo chown "$(id -u):$(id -g)" ~/.kube/config
 export KUBECONFIG=~/.kube/config

# Wait for k3s cluster node to be ready
 log "⏳ Waiting for k3s cluster to be ready..."
 kubectl wait --for=condition=ready node --all --timeout=180s
 log "✅ k3s cluster is ready."

# Install Helm if not present
 if ! command -v helm &> /dev/null; then
 log "📥 Installing Helm binary..."
 # Fetch the latest Helm release tag
 HELM_VERSION=$(curl -s https://api.github.com/repos/helm/helm/releases/latest | grep '"tag_name":' | sed -E 's/."([^"]+)"./\1/')
 curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz" | tar -xz
 sudo mv linux-amd64/helm /usr/local/bin/
 rm -rf linux-amd64
 log "✅ Helm binary installed."
 else
 log "✔️ Helm is already available."
 fi

# 2. User Inputs
 log "⌨️ Please enter the configuration details:"
 read -p "👤 DOCKER_USERNAME: " DOCKER_USERNAME
 read -s -p "🔑 DOCKER_PASSWORD: " DOCKER_PASSWORD
 echo "" # For newline after hidden password input
 read -p "🌐 Enter Hostname : " PAM_HOSTNAME

# Define Repository Variable
 MY_REPO="docker.io/$DOCKER_USERNAME"

# 3. Registry Login
 log "🔐 Authenticating with Docker Hub OCI Registry..."
 echo "$DOCKER_PASSWORD" | helm registry login registry-1.docker.io -u "$DOCKER_USERNAME" --password-stdin

# 4. Deployment (OCI-Native)

# Install cert-manager CRDs via kubectl — avoids Helm ownership conflicts on re-runs
 log "📦 Applying cert-manager CRDs..."
 kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.14.0/cert-manager.crds.yaml
 log "✅ cert-manager CRDs applied."

# Install cert-manager — skip CRDs since we applied them above
 log "📦 Installing cert-manager..."
 helm upgrade --install cert-manager oci://$MY_REPO/cert-manager \
 --version v1.14.0 \
 --set crds.enabled=true \
 --set image.repository="$MY_REPO/cert-manager-controller" \
 --set webhook.image.repository="$MY_REPO/cert-manager-webhook" \
 --set cainjector.image.repository="$MY_REPO/cert-manager-cainjector" \
 --namespace cert-manager --create-namespace
 kubectl wait --timeout=5m -n cert-manager \
 deployment/cert-manager --for=condition=Available
 kubectl wait --timeout=5m -n cert-manager \
 deployment/cert-manager-webhook --for=condition=Available
 log "✅ cert-manager is ready."

# Install Envoy Gateway controller — must be present before GatewayClass is created
 log "📦 Installing Envoy Gateway controller..."
 helm upgrade --install envoy-gateway oci://$MY_REPO/gateway-helm \
 --version v1.0.0 --skip-crds \
 --namespace envoy-gateway-system --create-namespace

 kubectl wait --timeout=5m -n envoy-gateway-system \
 deployment/envoy-gateway --for=condition=Available
 log "✅ Envoy Gateway controller is ready."

log "📦 Installing PAM Infrastructure..."
 helm upgrade --install pam-infra oci://$MY_REPO/pam-charts \
 --set global.domain="$PAM_HOSTNAME" \
 --set core-chart-alias.hostname="$PAM_HOSTNAME" \
 --set keycloak.enabled=true \
 --namespace pam --create-namespace

log "✨ Setup completed! Your PAM infrastructure is being deployed. 🎉"
