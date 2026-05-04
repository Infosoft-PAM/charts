#!/usr/bin/env bash
set -e

# Configuration
REGISTRY="registry-1.docker.io"
REPO="amitbbd"
CHART_DIR=$(dirname "$0")/..
DOCKER_HUB_USERNAME="amitbbd"

# Check for required environment variables
if [ -z "$DOCKER_TOKEN" ]; then
  echo "Error: DOCKER_TOKEN must be set"
  exit 1
fi

echo "Logging into Helm registry at $REGISTRY..."
echo "$DOCKER_TOKEN" | helm registry login "$REGISTRY" -u "$DOCKER_HUB_USERNAME" --password-stdin

cd "$CHART_DIR"

echo "Updating dependencies..."
helm dependency update

echo "Packaging the umbrella chart..."
helm package .

echo "Cleaning up charts/ directory..."
rm -rf charts/

echo "Done! The packaged chart is ready."
