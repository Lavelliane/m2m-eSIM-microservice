#!/usr/bin/env bash
#
# build-images.sh
# ---------------
# Build Docker images for M2M RSP simulation
#
# Usage:
#   ./build-images.sh [--registry REGISTRY] [--tag TAG]

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)

# Default values
REGISTRY=""
TAG="latest"

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --registry)
            REGISTRY="$2"
            shift 2
            ;;
        --tag)
            TAG="$2"
            shift 2
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --registry REG    Docker registry (e.g., docker.io/myuser)"
            echo "  --tag TAG         Image tag (default: latest)"
            echo ""
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Determine image names
if [ -n "$REGISTRY" ]; then
    IMAGE_PREFIX="$REGISTRY/"
else
    IMAGE_PREFIX="m2m-rsp/"
fi

SM_DP_IMAGE="${IMAGE_PREFIX}sm-dp:${TAG}"
SM_SR_IMAGE="${IMAGE_PREFIX}sm-sr:${TAG}"
EUICC_IMAGE="${IMAGE_PREFIX}euicc:${TAG}"
ORCHESTRATOR_IMAGE="${IMAGE_PREFIX}orchestrator:${TAG}"

echo "=========================================="
echo "Building M2M RSP Docker Images"
echo "=========================================="
echo "Repository root: $REPO_ROOT"
echo "SM-DP image:     $SM_DP_IMAGE"
echo "SM-SR image:     $SM_SR_IMAGE"
echo "eUICC image:     $EUICC_IMAGE"
echo "Orchestrator:    $ORCHESTRATOR_IMAGE"
echo "=========================================="
echo ""

cd "$REPO_ROOT"

# Build main Dockerfile (used for all services)
# Note: All services use the same Dockerfile (different CMD in manifests)
echo "[1/4] Building service images (SM-DP, SM-SR, eUICC)..."
docker build -t "$SM_DP_IMAGE" -f Dockerfile .
docker tag "$SM_DP_IMAGE" "$SM_SR_IMAGE"
docker tag "$SM_DP_IMAGE" "$EUICC_IMAGE"

echo "[2/4] Building orchestrator image..."
docker build -t "$ORCHESTRATOR_IMAGE" \
    -f k8s/orchestrator/Dockerfile \
    k8s/orchestrator/

echo ""
echo "=========================================="
echo "Build complete!"
echo "=========================================="
echo ""
echo "Images built:"
docker images | grep -E "(sm-dp|sm-sr|euicc|orchestrator)" | grep "$TAG"

# Detect Kubernetes environment and import images
echo ""
echo "[3/4] Detecting Kubernetes environment..."

if command -v microk8s &> /dev/null && microk8s status &> /dev/null; then
    echo "✓ Detected microk8s"
    echo "[4/4] Importing images to microk8s..."
    docker save "$SM_DP_IMAGE" | microk8s ctr image import -
    docker save "$SM_SR_IMAGE" | microk8s ctr image import -
    docker save "$EUICC_IMAGE" | microk8s ctr image import -
    docker save "$ORCHESTRATOR_IMAGE" | microk8s ctr image import -
    echo "✓ Images imported to microk8s successfully"
    
elif command -v minikube &> /dev/null && minikube status &> /dev/null; then
    echo "✓ Detected minikube"
    echo "[4/4] Loading images to minikube..."
    minikube image load "$SM_DP_IMAGE"
    minikube image load "$SM_SR_IMAGE"
    minikube image load "$EUICC_IMAGE"
    minikube image load "$ORCHESTRATOR_IMAGE"
    echo "✓ Images loaded to minikube successfully"
    
elif command -v kind &> /dev/null; then
    # Try to detect kind cluster
    if kind get clusters 2>/dev/null | grep -q .; then
        CLUSTER=$(kind get clusters | head -n1)
        echo "✓ Detected kind cluster: $CLUSTER"
        echo "[4/4] Loading images to kind..."
        kind load docker-image "$SM_DP_IMAGE" --name "$CLUSTER"
        kind load docker-image "$SM_SR_IMAGE" --name "$CLUSTER"
        kind load docker-image "$EUICC_IMAGE" --name "$CLUSTER"
        kind load docker-image "$ORCHESTRATOR_IMAGE" --name "$CLUSTER"
        echo "✓ Images loaded to kind successfully"
    else
        echo "⚠ kind found but no clusters detected"
        echo ""
        echo "To load images manually:"
        echo "  kind load docker-image $SM_DP_IMAGE"
        echo "  kind load docker-image $SM_SR_IMAGE"
        echo "  kind load docker-image $EUICC_IMAGE"
        echo "  kind load docker-image $ORCHESTRATOR_IMAGE"
    fi
    
elif command -v kubectl &> /dev/null; then
    # Generic kubectl - check if it's a cloud cluster or local
    CONTEXT=$(kubectl config current-context 2>/dev/null || echo "unknown")
    echo "✓ Using kubectl context: $CONTEXT"
    echo ""
    echo "⚠ Could not auto-detect local Kubernetes (microk8s/minikube/kind)"
    echo ""
    echo "If using a cloud cluster, push images to a registry:"
    echo "  docker push $SM_DP_IMAGE"
    echo "  docker push $SM_SR_IMAGE"
    echo "  docker push $EUICC_IMAGE"
    echo "  docker push $ORCHESTRATOR_IMAGE"
    echo ""
    echo "If using a local cluster, import images manually or use:"
    echo "  - microk8s: docker save <image> | microk8s ctr image import -"
    echo "  - minikube: minikube image load <image>"
    echo "  - kind: kind load docker-image <image>"
else
    echo "⚠ No Kubernetes environment detected"
    echo ""
    echo "Images built locally. To use them:"
    echo "  1. Install kubectl and configure cluster access"
    echo "  2. Push to registry: docker push <image>"
    echo "  3. Or use local cluster import commands above"
fi
echo ""
