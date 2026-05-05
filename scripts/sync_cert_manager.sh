#!/bin/bash

# ========================================================
# VERSION CONTROL
# ========================================================
USERNAME="amitbbd"
MY_REPO="docker.io/$USERNAME"
CERT_MANAGER_VER="v1.14.0"

# --- 1. Images Mapping ---
declare -A IMAGES=(
    ["cert-manager-controller"]="quay.io/jetstack/cert-manager-controller:$CERT_MANAGER_VER"
    ["cert-manager-webhook"]="quay.io/jetstack/cert-manager-webhook:$CERT_MANAGER_VER"
    ["cert-manager-cainjector"]="quay.io/jetstack/cert-manager-cainjector:$CERT_MANAGER_VER"
)

# --- 2. Helm Charts Mapping (Format: Name|Repo_URL|Version) ---
# Yahan humne separator badal kar '|' kar diya hai taaki URL ka ':' conflict na kare
CHARTS=(
    "cert-manager|https://charts.jetstack.io|$CERT_MANAGER_VER"
)

echo "🔐 Logging into Docker Hub..."
# Make sure you are logged in to docker first: docker login
helm registry login registry-1.docker.io -u "$USERNAME"

# --- PHASE 1: SYNC IMAGES ---
echo "🖼️ Starting Image Sync..."
for APP in "${!IMAGES[@]}"; do
    SOURCE="${IMAGES[$APP]}"
    VERSION=$(echo $SOURCE | cut -d':' -f2)
    echo "Processing Image: $APP (Version: $VERSION)"
    
    docker pull $SOURCE
    docker tag $SOURCE $MY_REPO/$APP:$VERSION
    docker push $MY_REPO/$APP:$VERSION
    
    # Optional: local cleanup to save space
    docker rmi $SOURCE
done

# --- PHASE 2: SYNC HELM CHARTS (OCI) ---
echo "📦 Starting Helm Chart Sync (OCI Mode)..."
for ENTRY in "${CHARTS[@]}"; do
    # Ab hum '|' separator use kar rahe hain parse karne ke liye
    IFS='|' read -r NAME REPO VER <<< "$ENTRY"
    echo "------------------------------------------"
    echo "Processing Chart: $NAME"
    echo "Repo URL: $REPO"
    echo "Version: $VER"
    
    # 1. Repo add and update
    helm repo add $NAME $REPO
    helm repo update
    
    # 2. Pull chart locally
    # Version se 'v' hatane ki zarurat nahi agar filename waisa hi hai
    helm pull $NAME/$NAME --version $VER
    
    # 3. Push to Docker Hub as OCI
    # Helm pull filename format: name-version.tgz (e.g., cert-manager-v1.14.0.tgz)
    # Hume 'v' ko handle karna hoga filename ke liye
    FILE_NAME="${NAME}-${VER}.tgz"
    
    if [ -f "$FILE_NAME" ]; then
        echo "Pushing $FILE_NAME to OCI registry..."
        helm push "$FILE_NAME" oci://registry-1.docker.io/$USERNAME
        rm "$FILE_NAME"
    else
        # Kuch cases mein version bina 'v' ke hota hai filename mein
        FILE_NAME_NO_V="${NAME}-${VER#v}.tgz"
        if [ -f "$FILE_NAME_NO_V" ]; then
             echo "Pushing $FILE_NAME_NO_V to OCI registry..."
             helm push "$FILE_NAME_NO_V" oci://registry-1.docker.io/$UserName
             rm "$FILE_NAME_NO_V"
        else
             echo "❌ Error: Could not find chart file for $NAME"
        fi
    fi
done

echo "✅ All Images and Charts are now on $MY_REPO"