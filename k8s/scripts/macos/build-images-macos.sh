#!/usr/bin/env bash
#
# build-images-macos.sh
# ---------------------
# Build Docker images for M2M RSP simulation on macOS
# Compatible with Docker Desktop, minikube, and kind
#
# Usage:
#   ./build-images-macos.sh [--registry REGISTRY] [--tag TAG]

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../../.." && pwd)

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
    IMAGE_PREFIX="docker.io/m2m-rsp/"
fi

SM_DP_IMAGE="${IMAGE_PREFIX}sm-dp:${TAG}"
SM_SR_IMAGE="${IMAGE_PREFIX}sm-sr:${TAG}"
EUICC_IMAGE="${IMAGE_PREFIX}euicc:${TAG}"
ORCHESTRATOR_IMAGE="${IMAGE_PREFIX}orchestrator:${TAG}"

echo "=========================================="
echo "Building M2M RSP Docker Images (macOS)"
echo "=========================================="
echo "Repository root: $REPO_ROOT"
echo "SM-DP image:     $SM_DP_IMAGE"
echo "SM-SR image:     $SM_SR_IMAGE"
echo "eUICC image:     $EUICC_IMAGE"
echo "Orchestrator:    $ORCHESTRATOR_IMAGE"
echo "=========================================="
echo ""

# Verify Docker is running
if ! docker info &> /dev/null; then
    echo "ERROR: Docker is not running."
    echo "Please start Docker Desktop and try again."
    exit 1
fi

cd "$REPO_ROOT"

# Build main Dockerfile (used for all services)
echo "[1/2] Building service images (SM-DP, SM-SR, eUICC)..."
docker build -t "$SM_DP_IMAGE" -f Dockerfile .
docker tag "$SM_DP_IMAGE" "$SM_SR_IMAGE"
docker tag "$SM_DP_IMAGE" "$EUICC_IMAGE"

echo "[2/2] Building orchestrator image..."
docker build -t "$ORCHESTRATOR_IMAGE" \
    -f k8s/orchestrator/Dockerfile \
    k8s/orchestrator/

echo ""
echo "=========================================="
echo "Build complete!"
echo "=========================================="
echo ""
echo "Images built:"
docker images | grep -E "(sm-dp|sm-sr|euicc|orchestrator)" | grep "$TAG" || true

# Detect Kubernetes environment and import images
echo ""
echo "[3/4] Detecting Kubernetes environment..."

if command -v minikube &> /dev/null && minikube status &> /dev/null; then
    echo "✓ Detected minikube"
    echo "[4/4] Loading images to minikube..."
    minikube image load "$SM_DP_IMAGE"
    minikube image load "$SM_SR_IMAGE"
    minikube image load "$EUICC_IMAGE"
    minikube image load "$ORCHESTRATOR_IMAGE"
    echo "✓ Images loaded to minikube successfully"
    
elif command -v kind &> /dev/null && kind get clusters 2>/dev/null | grep -q .; then
    CLUSTER=$(kind get clusters | head -n1)
    echo "✓ Detected kind cluster: $CLUSTER"
    echo "[4/4] Loading images to kind..."
    kind load docker-image "$SM_DP_IMAGE" --name "$CLUSTER"
    kind load docker-image "$SM_SR_IMAGE" --name "$CLUSTER"
    kind load docker-image "$EUICC_IMAGE" --name "$CLUSTER"
    kind load docker-image "$ORCHESTRATOR_IMAGE" --name "$CLUSTER"
    echo "✓ Images loaded to kind successfully"
    
elif command -v kubectl &> /dev/null; then
    # Check if it's Docker Desktop
    CONTEXT=$(kubectl config current-context 2>/dev/null || echo "unknown")
    if echo "$CONTEXT" | grep -q "docker-desktop"; then
        echo "✓ Using Docker Desktop for Mac"
        echo "[4/4] Images are already available to Docker Desktop Kubernetes"
        echo "✓ No additional import needed"
    else
        echo "✓ Using kubectl context: $CONTEXT"
        echo ""
        echo "⚠ Images built locally. If using a remote cluster:"
        echo ""
        echo "  Push images to a registry:"
        echo "    docker push $SM_DP_IMAGE"
        echo "    docker push $SM_SR_IMAGE"
        echo "    docker push $EUICC_IMAGE"
        echo "    docker push $ORCHESTRATOR_IMAGE"
        echo ""
        echo "  Or use local cluster commands:"
        echo "    - minikube: minikube image load <image>"
        echo "    - kind: kind load docker-image <image>"
    fi
else
    echo "⚠ No Kubernetes environment detected"
    echo ""
    echo "Images built locally. To use them:"
    echo "  1. Install kubectl and configure cluster access"
    echo "  2. For Docker Desktop: Enable Kubernetes in Docker Desktop preferences"
    echo "  3. For minikube: brew install minikube && minikube start"
    echo "  4. For kind: brew install kind && kind create cluster"
fi

echo ""
echo "=========================================="
echo "Build and import complete!"
echo "=========================================="
echo ""
echo "Next steps:"
echo "  1. Deploy to Kubernetes: ./setup-macos.sh"
echo "  2. Run simulation:       ./run-simulation-macos.sh"
echo ""

