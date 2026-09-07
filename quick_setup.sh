#!/bin/bash

# ==============================================================================
# quick_setup.sh - OCI-Native PAM Infrastructure Script (k3s)
# ==============================================================================

set -e

# Parse arguments
NON_INTERACTIVE=false
while [[ $# -gt 0 ]]; do
  case $1 in
    -u|--username)
      DOCKER_USERNAME="$2"
      shift 2
      ;;
    -p|--password)
      DOCKER_PASSWORD="$2"
      shift 2
      ;;
    -h|--hostname)
      PAM_HOSTNAME="$2"
      shift 2
      ;;
    --non-interactive)
      NON_INTERACTIVE=true
      shift
      ;;
    *)
      echo "Unknown option: $1"
      echo "Usage: $0 [-u|--username USER] [-p|--password PASS] [-h|--hostname HOST] [--non-interactive]"
      exit 1
      ;;
  esac
done

# Logging helper with emojis
log() {
  echo -e "\n\033[1;34m$1\033[0m"
}

# ==============================================================================
# Helper to fetch the latest chart version from Docker Hub (no jq needed)
# ==============================================================================
get_latest_dockerhub_tag() {
  local repo="$1"
  curl -s "https://hub.docker.com/v2/repositories/${repo}/tags?page_size=100" 2>/dev/null | \
    grep -o '"name":"[^"]*"' | \
    sed 's/"name":"//g; s/"//g' | \
    grep -v "^latest$" | \
    sort -V | \
    tail -1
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
cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
chown "$(id -u):$(id -g)" ~/.kube/config
chmod 600 ~/.kube/config
export KUBECONFIG=~/.kube/config

# Determine kubectl command and export for Helm
if kubectl cluster-info &> /dev/null; then
  KUBECTL_CMD="kubectl"
  log "✅ kubectl is connected to k3s."
else
  KUBECTL_CMD="k3s kubectl"
  log "⚠️ kubectl not working, falling back to 'k3s kubectl'."
fi

# Export KUBECONFIG for Helm so it can find the cluster
export KUBECONFIG=~/.kube/config

# Wait for k3s cluster node to be ready
log "⏳ Waiting for k3s cluster to be ready..."
$KUBECTL_CMD wait --for=condition=ready node --all --timeout=180s
log "✅ k3s cluster is ready."

# Install Helm if not present
if ! command -v helm &> /dev/null; then
  log "📥 Installing Helm binary..."
  curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
  log "✅ Helm binary installed."
else
  log "✔️ Helm is already available."
fi

# 2. User Inputs
DOCKER_USERNAME="${DOCKER_USERNAME:-}"
DOCKER_PASSWORD="${DOCKER_PASSWORD:-}"
PAM_HOSTNAME="${PAM_HOSTNAME:-}"

if [ -z "$DOCKER_USERNAME" ] || [ -z "$DOCKER_PASSWORD" ] || [ -z "$PAM_HOSTNAME" ]; then
    if [ "$NON_INTERACTIVE" = true ]; then
        echo -e "\n\033[1;31m❌ Error: Missing required configuration parameters for non-interactive mode.\033[0m" >&2
        echo "Please provide --username, --password, and --hostname." >&2
        exit 1
    fi

    log "⌨️ Please enter the configuration details:"
    if [ -z "$DOCKER_USERNAME" ]; then
        read -p "👤 DOCKER_USERNAME: " DOCKER_USERNAME
    fi
    if [ -z "$DOCKER_PASSWORD" ]; then
        read -s -p "🔑 DOCKER_PASSWORD: " DOCKER_PASSWORD
        echo "" # For newline after hidden password input
    fi
    if [ -z "$PAM_HOSTNAME" ]; then
        read -p "🌐 Enter Hostname : " PAM_HOSTNAME
    fi
fi

# Define Repository Variable
MY_REPO="docker.io/$DOCKER_USERNAME"

# 3. Registry Login
log "🔐 Authenticating with Docker Hub OCI Registry..."
echo "$DOCKER_PASSWORD" | helm registry login registry-1.docker.io -u "$DOCKER_USERNAME" --password-stdin

# ==============================================================================
# Fetch latest version dynamically ONLY for pam-charts
# cert-manager and gateway-helm keep their original hardcoded versions
# ==============================================================================
log "🔍 Fetching latest pam-charts version from Docker Hub..."

PAM_VERSION=$(get_latest_dockerhub_tag "${DOCKER_USERNAME}/pam-charts")
if [ -z "$PAM_VERSION" ]; then
  PAM_VERSION=""
  log "⚠️ Could not fetch pam-charts version, will use latest"
else
  log "📦 Latest pam-charts version: $PAM_VERSION"
fi

# cert-manager and gateway-helm use original hardcoded versions
CERT_MANAGER_VERSION="v1.14.0"
GATEWAY_VERSION="v1.0.0"

log "📦 cert-manager version: $CERT_MANAGER_VERSION (pinned)"
log "📦 gateway-helm version: $GATEWAY_VERSION (pinned)"

# 4. Deployment (OCI-Native)

# Install cert-manager CRDs via kubectl — avoids Helm ownership conflicts on re-runs
log "📦 Applying cert-manager CRDs..."
$KUBECTL_CMD apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.14.0/cert-manager.crds.yaml
log "✅ cert-manager CRDs applied."

# Install cert-manager — skip CRDs since we applied them above
log "📦 Installing cert-manager version $CERT_MANAGER_VERSION..."
helm upgrade --install cert-manager "oci://$MY_REPO/cert-manager" \
  --version "$CERT_MANAGER_VERSION" \
  --set crds.enabled=true \
  --set image.repository="$MY_REPO/cert-manager-controller" \
  --set webhook.image.repository="$MY_REPO/cert-manager-webhook" \
  --set cainjector.image.repository="$MY_REPO/cert-manager-cainjector" \
  --namespace cert-manager --create-namespace

$KUBECTL_CMD wait --timeout=5m -n cert-manager \
  deployment/cert-manager --for=condition=Available
$KUBECTL_CMD wait --timeout=5m -n cert-manager \
  deployment/cert-manager-webhook --for=condition=Available
log "✅ cert-manager is ready."

# Install Kubernetes Gateway API CRDs required by Envoy Gateway
log "📦 Applying Kubernetes Gateway API CRDs..."
$KUBECTL_CMD apply -f https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.0.0/experimental-install.yaml
log "✅ Gateway API CRDs applied."

# Install Envoy Gateway controller
log "📦 Pulling Envoy Gateway chart to extract CRDs... (version $GATEWAY_VERSION)"
TMP_DIR=$(mktemp -d)
cd "$TMP_DIR"
helm pull "oci://$MY_REPO/gateway-helm" --version "$GATEWAY_VERSION"
tar -xzf gateway-helm-*.tgz
log "📦 Applying Envoy Gateway CRDs..."
$KUBECTL_CMD apply -f gateway-helm/crds/
cd - > /dev/null
rm -rf "$TMP_DIR"
log "✅ Envoy Gateway CRDs applied."

log "📦 Installing Envoy Gateway controller version $GATEWAY_VERSION..."
helm upgrade --install envoy-gateway "oci://$MY_REPO/gateway-helm" \
  --version "$GATEWAY_VERSION" \
  --namespace envoy-gateway-system --create-namespace

$KUBECTL_CMD wait --timeout=5m -n envoy-gateway-system \
  deployment/envoy-gateway --for=condition=Available
log "✅ Envoy Gateway controller is ready."

log "📦 Installing PAM Infrastructure..."
if [ -n "$PAM_VERSION" ]; then
  helm upgrade --install pam-infra "oci://$MY_REPO/pam-charts" \
    --version "$PAM_VERSION" \
    --set global.domain="$PAM_HOSTNAME" \
    --set core-chart-alias.hostname="$PAM_HOSTNAME" \
    --set keycloak.enabled=true \
    --namespace pam --create-namespace
else
  helm upgrade --install pam-infra "oci://$MY_REPO/pam-charts" \
    --set global.domain="$PAM_HOSTNAME" \
    --set core-chart-alias.hostname="$PAM_HOSTNAME" \
    --set keycloak.enabled=true \
    --namespace pam --create-namespace
fi

log "✨ Setup completed! Your PAM infrastructure is being deployed. 🎉"
