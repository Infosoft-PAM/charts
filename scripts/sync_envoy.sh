#!/bin/bash

# ========================================================
# VERSION CONTROL - Envoy Specific
# ========================================================
USERNAME="amitbbd"
MY_REPO="docker.io/$USERNAME"
ENVOY_GW_VER="v1.0.0" 
ENVOY_PROXY_VER="v1.29.2"

# --- 1. Images Mapping ---
declare -A IMAGES=(
    ["envoy-gateway"]="docker.io/envoyproxy/gateway:$ENVOY_GW_VER"
    ["envoy-proxy"]="docker.io/envoyproxy/envoy:$ENVOY_PROXY_VER"
)

echo "🔐 Logging into Docker Hub..."
helm registry login registry-1.docker.io -u "$USERNAME"

# --- PHASE 1: SYNC IMAGES ---
echo "🖼️ Starting Envoy Image Sync..."
for APP in "${!IMAGES[@]}"; do
    SOURCE="${IMAGES[$APP]}"
    VERSION=$(echo $SOURCE | rev | cut -d':' -f1 | rev)
    
    echo "Processing Image: $APP (Version: $VERSION)"
    docker pull $SOURCE
    docker tag $SOURCE $MY_REPO/$APP:$VERSION
    docker push $MY_REPO/$APP:$VERSION
    docker rmi $SOURCE
done

# --- PHASE 2: SYNC HELM CHARTS (OCI to OCI) ---
echo "📦 Starting Envoy Helm Chart Sync (OCI Mode)..."

# Envoy Gateway official OCI path
SOURCE_CHART="oci://docker.io/envoyproxy/gateway-helm"
CHART_NAME="gateway-helm"

echo "------------------------------------------"
echo "Pulling Chart from: $SOURCE_CHART"
echo "Version: $ENVOY_GW_VER"

# 1. Pull directly from OCI (No repo add needed)
helm pull $SOURCE_CHART --version $ENVOY_GW_VER

# 2. Identify the pulled file
# Note: OCI pulls often name the file as gateway-helm-1.0.0.tgz (v remove ho jata hai)
FILE_NAME="${CHART_NAME}-${ENVOY_GW_VER#v}.tgz"

if [ -f "$FILE_NAME" ]; then
    echo "Pushing $FILE_NAME to $MY_REPO/envoy-gateway-helm..."
    # Custom name for your repo 
    helm push "$FILE_NAME" oci://registry-1.docker.io/$USERNAME
    rm "$FILE_NAME"
else
    # Fallback check for filename with 'v'
    FILE_NAME_V="${CHART_NAME}-${ENVOY_GW_VER}.tgz"
    if [ -f "$FILE_NAME_V" ]; then
        helm push "$FILE_NAME_V" oci://registry-1.docker.io/$USERNAME
        rm "$FILE_NAME_V"
    else
        echo "❌ Error: Could not find pulled chart file $FILE_NAME"
        ls -lh *.tgz 2>/dev/null # Debugging ke liye files list karein
    fi
fi

echo "✅ Envoy Images and Charts are now on $MY_REPO"