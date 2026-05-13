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

# Install kind if not present
if ! command -v kind &> /dev/null; then
    log "📥 Installing kind binary..."
    KIND_VERSION=$(curl -s https://api.github.com/repos/kubernetes-sigs/kind/releases/latest | grep '"tag_name":' | sed -E 's/.*"([^"]+)".*/\1/')
    curl -Lo ./kind "https://kind.sigs.k8s.io/dl/${KIND_VERSION}/kind-linux-amd64"
    chmod +x ./kind
    sudo mv ./kind /usr/local/bin/kind
    log "✅ kind binary installed."
else
    log "✔ kind is already available."
fi

# 2. Cluster Creation
log "🏗️ Checking Kubernetes cluster..."
if ! kubectl cluster-info &> /dev/null; then
    log "🚀 No active cluster found. Creating a Kind cluster with port mappings..."
    if ! command -v docker &> /dev/null; then
        echo "❌ Error: Docker is required to create a kind cluster. Please install Docker and try again."
        exit 1
    fi
    # Delete any existing cluster with the same name (safe in a dev environment)
    kind delete cluster --name pam-cluster &>/dev/null || true
    kind create cluster --name pam-cluster --config $(pwd)/kind-config.yaml
    log "✅ Kind cluster 'pam-cluster' created with host port mappings."
else
    log "✔ Using existing Kubernetes cluster."
fi

# 3. User Inputs
log "⌨️ Please enter the configuration details:"
read -p "👤 DOCKER_USERNAME: " DOCKER_USERNAME
read -s -p "🔑 DOCKER_PASSWORD: " DOCKER_PASSWORD
echo "" # For newline after hidden password input
read -p "🌐 PAM_HOSTNAME: " PAM_HOSTNAME

# Define Repository Variable
MY_REPO="docker.io/$DOCKER_USERNAME"

# 4. Registry Login
log "🔐 Authenticating with Docker Hub OCI Registry..."
echo "$DOCKER_PASSWORD" | helm registry login registry-1.docker.io -u "$DOCKER_USERNAME" --password-stdin

# 5. Dependency Deployment
log "📦 Installing MetalLB for Network Load Balancer..."
kubectl apply -f https://raw.githubusercontent.com/metallb/metallb/v0.14.3/config/manifests/metallb-native.yaml
log "⏳ Waiting for MetalLB to be ready..."
sleep 10
kubectl wait --namespace metallb-system --for=condition=ready pod --selector=component=controller --timeout=300s

log "⚙️ Configuring MetalLB IPAddressPool..."
KIND_IP=$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' pam-cluster-control-plane)
PREFIX=$(echo $KIND_IP | cut -d. -f1,2)
IP_RANGE="${PREFIX}.255.200-${PREFIX}.255.250"

cat <<EOF | kubectl apply -f -
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata:
  name: kind-address-pool
  namespace: metallb-system
spec:
  addresses:
  - ${IP_RANGE}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata:
  name: kind-l2-advertisement
  namespace: metallb-system
EOF
log "✅ MetalLB configured with IP range ${IP_RANGE}."

log "📦 Installing Cert-Manager..."
helm upgrade --install cert-manager "oci://$MY_REPO/cert-manager" \
    --version "v1.14.0" \
    --namespace cert-manager --create-namespace \
    --set installCRDs=true \
    --set image.repository="$MY_REPO/cert-manager-controller" \
    --set webhook.image.repository="$MY_REPO/cert-manager-webhook" \
    --set cainjector.image.repository="$MY_REPO/cert-manager-cainjector"

log "⏳ Waiting for Cert-Manager to be ready..."
sleep 5
kubectl wait --for=condition=available --timeout=300s deployment/cert-manager -n cert-manager
kubectl wait --for=condition=available --timeout=300s deployment/cert-manager-webhook -n cert-manager
kubectl wait --for=condition=available --timeout=300s deployment/cert-manager-cainjector -n cert-manager

log "📦 Installing Envoy Gateway..."
helm upgrade --install envoy-gateway "oci://$MY_REPO/gateway-helm" \
    --version "v1.0.0" \
    --namespace envoy-gateway-system --create-namespace \
    --set deployment.image="$MY_REPO/envoy-gateway"

log "⏳ Waiting for Envoy Gateway to be ready..."
sleep 5
kubectl wait --for=condition=available --timeout=300s deployment/envoy-gateway -n envoy-gateway-system

# 6. Deployment (Local Chart)
log "📦 Installing PAM Infrastructure from local charts..."
helm dependency update ./chart
helm upgrade --install pam-infra ./chart \
    --set global.domain="$PAM_HOSTNAME" \
    --set cert-manager.enabled=true \
    --set envoy.enabled=true \
    --set envoy-gateway.proxy.image="$MY_REPO/envoy-proxy" \
    --namespace pam --create-namespace

log "✨ Setup completed! Your PAM infrastructure is being recovered. 🎉"
