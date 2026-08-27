#!/bin/bash

# ==============================================================================
# clean_infra.sh - PAM Infrastructure Clean-up/Uninstall Script
# ==============================================================================

# Logging helpers with colors and emojis
log() {
    echo -e "\n\033[1;34m$1\033[0m"
}

log_warn() {
    echo -e "\033[1;33m⚠️  $1\033[0m"
}

log_error() {
    echo -e "\033[1;31m❌ $1\033[0m"
}

log_success() {
    echo -e "\033[1;32m✅ $1\033[0m"
}

log "🧹 Starting PAM Infrastructure Clean-up..."

# Parse arguments
FORCE=false
for arg in "$@"; do
    case $arg in
        -y|--yes|--force)
            FORCE=true
            shift
            ;;
    esac
done

# 1. Interactive Confirmation
if [ "$FORCE" = false ]; then
    log_warn "This action will completely uninstall and delete the following resources from your Kubernetes cluster:"
    echo "  - Helm Release: 'pam-infra' (Core API, Keycloak, WebUI)"
    echo "  - Helm Release: 'envoy-gateway' (Envoy Proxy Gateway Controller)"
    echo "  - Helm Release: 'cert-manager' (Certificate Management Controller)"
    echo "  - Namespace: 'pam'"
    echo "  - Namespace: 'envoy-gateway-system'"
    echo "  - Namespace: 'cert-manager'"
    echo "  - Cluster-wide cert-manager Custom Resource Definitions (CRDs)"
    echo "  - Deleting postgres PVCs..."
    echo ""
    read -p "❓ Are you sure you want to proceed? [y/N]: " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        log_warn "Clean-up aborted by user."
        exit 0
    fi
fi

# 2. Check Prerequisites
log "🔍 Checking CLI tools and cluster connection..."

if ! command -v kubectl &> /dev/null; then
    log_error "kubectl is not installed. Unable to clean up cluster resources."
    exit 1
fi

if ! command -v helm &> /dev/null; then
    log_error "helm is not installed. Unable to clean up Helm releases."
    exit 1
fi

if ! kubectl cluster-info &> /dev/null; then
    log_error "Cannot connect to the Kubernetes cluster. Make sure your context is correct and the cluster is running."
    exit 1
fi

log_success "Prerequisites verified."

# 3. Uninstall Helm Releases and Namespaces

# --- Uninstall pam-infra (Core, WebUI, Keycloak) ---
log "📦 Uninstalling PAM Infrastructure ('pam-infra')..."
if helm status pam-infra -n pam &> /dev/null; then
    helm uninstall pam-infra -n pam
    log_success "pam-infra Helm release uninstalled."
else
    log_warn "pam-infra Helm release not found. Skipping."
fi

log "🗑️ Deleting postgres PVCs..."
kubectl delete pvc -n pam --all --ignore-not-found
log_success "✅ Postgres PVCs deleted."


log "🗑️ Deleting namespace 'pam'..."
if kubectl get namespace pam &> /dev/null; then
    kubectl delete namespace pam --timeout=3m
    log_success "Namespace 'pam' deleted."
else
    log_warn "Namespace 'pam' not found. Skipping."
fi

# --- Uninstall Envoy Gateway ---
log "📦 Uninstalling Envoy Gateway ('envoy-gateway')..."
if helm status envoy-gateway -n envoy-gateway-system &> /dev/null; then
    helm uninstall envoy-gateway -n envoy-gateway-system
    log_success "envoy-gateway Helm release uninstalled."
else
    log_warn "envoy-gateway Helm release not found. Skipping."
fi

log "🗑️ Deleting namespace 'envoy-gateway-system'..."
if kubectl get namespace envoy-gateway-system &> /dev/null; then
    kubectl delete namespace envoy-gateway-system --timeout=3m
    log_success "Namespace 'envoy-gateway-system' deleted."
else
    log_warn "Namespace 'envoy-gateway-system' not found. Skipping."
fi

# --- Uninstall cert-manager ---
log "📦 Uninstalling cert-manager..."
if helm status cert-manager -n cert-manager &> /dev/null; then
    helm uninstall cert-manager -n cert-manager
    log_success "cert-manager Helm release uninstalled."
else
    log_warn "cert-manager Helm release not found. Skipping."
fi

log "🗑️ Deleting namespace 'cert-manager'..."
if kubectl get namespace cert-manager &> /dev/null; then
    kubectl delete namespace cert-manager --timeout=3m
    log_success "Namespace 'cert-manager' deleted."
else
    log_warn "Namespace 'cert-manager' not found. Skipping."
fi

# --- Delete cert-manager CRDs ---
log "🗑️ Deleting cert-manager Custom Resource Definitions (CRDs)..."
CRD_URL="https://github.com/cert-manager/cert-manager/releases/download/v1.14.0/cert-manager.crds.yaml"
if kubectl delete -f "$CRD_URL" --ignore-not-found=true &> /dev/null; then
    log_success "cert-manager CRDs deleted."
else
    # Fallback to manual resource deletion if URL deletion fails
    log_warn "URL-based CRD deletion failed. Trying direct resource deletion..."
    kubectl delete crd \
        certificates.cert-manager.io \
        certificaterequests.cert-manager.io \
        challenges.acme.cert-manager.io \
        clusterissuers.cert-manager.io \
        issuers.cert-manager.io \
        orders.acme.cert-manager.io \
        --ignore-not-found=true
    log_success "cert-manager CRDs deleted."
fi

log_success "✨ Clean-up completed successfully! 🎉"
