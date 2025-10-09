#!/usr/bin/env bash
#
# setup-macos.sh
# --------------
# Deploy the M2M RSP simulation infrastructure to Kubernetes on macOS
# Compatible with Docker Desktop, minikube, and kind
#
# Usage:
#   ./setup-macos.sh [--euicc-count N] [--hardware-profile PROFILE] [--network-profile PROFILE]
#
# Examples:
#   ./setup-macos.sh --euicc-count 50 --hardware-profile B --network-profile lte
#   ./setup-macos.sh --euicc-count 100

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
K8S_DIR=$(cd "$SCRIPT_DIR/../.." && pwd)

# Default values
EUICC_COUNT=10
HARDWARE_PROFILE="C"
NETWORK_PROFILE="none"
USE_PFS="false"

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --euicc-count)
            EUICC_COUNT="$2"
            shift 2
            ;;
        --hardware-profile)
            HARDWARE_PROFILE="$2"
            shift 2
            ;;
        --network-profile)
            NETWORK_PROFILE="$2"
            shift 2
            ;;
        --use-pfs)
            USE_PFS="$2"
            shift 2
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --euicc-count N           Number of eUICC pods to deploy (default: 10)"
            echo "  --hardware-profile P      Hardware profile: A, B, C, D (default: C)"
            echo "  --network-profile P       Network profile: none, nb-iot, lte (default: none)"
            echo "  --use-pfs BOOL            Use Perfect Forward Secrecy: true/false (default: false)"
            echo ""
            echo "Hardware Profiles:"
            echo "  A - Constrained IoT (50-100m CPU, 64-128Mi RAM, 1 worker)"
            echo "  B - Embedded Gateway (0.5-1 CPU, 512Mi-1Gi RAM, 1 worker)"
            echo "  C - Edge Server (1-2 CPU, 1-4Gi RAM, 1 worker)"
            echo "  D - Cloud (2-4 CPU, 2-8Gi RAM, 1 worker)"
            echo ""
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

echo "=========================================="
echo "M2M RSP Simulation - macOS Setup"
echo "=========================================="
echo "eUICC count:       $EUICC_COUNT"
echo "Hardware profile:  $HARDWARE_PROFILE"
echo "Network profile:   $NETWORK_PROFILE"
echo "Use PFS:           $USE_PFS"
echo "=========================================="
echo ""

# Detect Kubernetes environment and set kubectl command
KUBECTL="kubectl"
K8S_ENV="kubectl"

# Check if kubectl is available
if ! command -v kubectl &> /dev/null; then
    echo "ERROR: kubectl not found. Please install kubectl first."
    echo ""
    echo "Installation options:"
    echo "  - Docker Desktop: Enable Kubernetes in preferences"
    echo "  - Homebrew: brew install kubectl"
    echo "  - Minikube: brew install minikube"
    exit 1
fi

# Detect specific Kubernetes environment
if command -v minikube &> /dev/null && minikube status &> /dev/null; then
    echo "✓ Detected minikube"
    K8S_ENV="minikube"
elif command -v kind &> /dev/null && kind get clusters 2>/dev/null | grep -q .; then
    echo "✓ Detected kind"
    K8S_ENV="kind"
elif kubectl config current-context 2>/dev/null | grep -q "docker-desktop"; then
    echo "✓ Detected Docker Desktop for Mac"
    K8S_ENV="docker-desktop"
else
    CONTEXT=$(kubectl config current-context 2>/dev/null || echo "none")
    echo "✓ Using kubectl context: $CONTEXT"
    K8S_ENV="kubectl"
fi

# Verify Docker is running
if ! docker info &> /dev/null; then
    echo "ERROR: Docker is not running."
    echo "Please start Docker Desktop and try again."
    exit 1
fi

echo ""
echo "=========================================="
echo "Step 1: Building Docker Images"
echo "=========================================="
cd "$K8S_DIR/.."

echo "Building service images (SM-DP, SM-SR, eUICC)..."
docker build -t docker.io/m2m-rsp/sm-dp:latest -f Dockerfile . -q
docker tag docker.io/m2m-rsp/sm-dp:latest docker.io/m2m-rsp/sm-sr:latest
docker tag docker.io/m2m-rsp/sm-dp:latest docker.io/m2m-rsp/euicc:latest

echo "Building orchestrator image..."
docker build -t docker.io/m2m-rsp/orchestrator:latest -f k8s/orchestrator/Dockerfile k8s/orchestrator/ -q

echo "✓ Images built successfully"

# Import images into Kubernetes environment
echo ""
echo "Importing images to $K8S_ENV..."
if [ "$K8S_ENV" = "minikube" ]; then
    echo "Loading images to minikube..."
    minikube image load docker.io/m2m-rsp/sm-dp:latest
    minikube image load docker.io/m2m-rsp/sm-sr:latest
    minikube image load docker.io/m2m-rsp/euicc:latest
    minikube image load docker.io/m2m-rsp/orchestrator:latest
    echo "  ✓ Images loaded to minikube"
elif [ "$K8S_ENV" = "kind" ]; then
    CLUSTER=$(kind get clusters | head -n1)
    echo "Loading images to kind cluster: $CLUSTER"
    kind load docker-image docker.io/m2m-rsp/sm-dp:latest --name "$CLUSTER"
    kind load docker-image docker.io/m2m-rsp/sm-sr:latest --name "$CLUSTER"
    kind load docker-image docker.io/m2m-rsp/euicc:latest --name "$CLUSTER"
    kind load docker-image docker.io/m2m-rsp/orchestrator:latest --name "$CLUSTER"
    echo "  ✓ Images loaded to kind"
else
    # Docker Desktop or generic kubectl - images are already available
    echo "  ✓ Using local Docker images (accessible to cluster)"
fi

cd "$SCRIPT_DIR"

# Step 2: Apply base manifests
echo ""
echo "=========================================="
echo "Step 2: Deploying Kubernetes Resources"
echo "=========================================="
echo "[2.1] Creating namespace and configmap..."
$KUBECTL apply -f "$K8S_DIR/00-namespace.yaml"

# Update configmap with network profile and PFS setting
$KUBECTL create configmap m2m-rsp-config \
    --from-literal=RSP_PSK=00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff \
    --from-literal=RSP_USE_PFS_DEFAULT="$USE_PFS" \
    --from-literal=RSP_PROFILE_SIZE=1024 \
    --from-literal=RSP_REGISTER_DELAY_MS=0 \
    --from-literal=RSP_ES3_DELAY_MS=0 \
    --from-literal=RSP_ES5_DELAY_MS=0 \
    --from-literal=RSP_ES8_DELAY_MS=0 \
    --from-literal=NETWORK_PROFILE="$NETWORK_PROFILE" \
    --namespace=m2m-rsp-sim \
    --dry-run=client -o yaml | $KUBECTL apply -f -

echo "[2.2] Deploying SM-DP, SM-SR, and eUICC..."
$KUBECTL apply -f "$K8S_DIR/02-sm-dp.yaml"
$KUBECTL apply -f "$K8S_DIR/03-sm-sr.yaml"
$KUBECTL apply -f "$K8S_DIR/04-euicc.yaml"

echo "[2.3] Scaling eUICC to $EUICC_COUNT replicas..."
$KUBECTL scale statefulset euicc --replicas=$EUICC_COUNT -n m2m-rsp-sim

# Apply hardware profile resource limits
echo "[2.4] Applying hardware profile $HARDWARE_PROFILE..."
case "$(echo "$HARDWARE_PROFILE" | tr '[:lower:]' '[:upper:]')" in
    A)
        # Constrained IoT: Extremely limited resources - realistic for embedded MCU
        # SM-DP/SR: 100m CPU, 128Mi RAM (minimal server resources)
        # eUICC: 50m CPU, 64Mi RAM (true embedded device constraints)
        # Single worker only - no concurrency available
        echo "  Profile A: Constrained IoT (50-100m CPU, 64-128Mi RAM, 1 worker)"
        $KUBECTL set resources deployment sm-dp -n m2m-rsp-sim --limits=cpu=100m,memory=128Mi --requests=cpu=50m,memory=64Mi
        $KUBECTL set resources deployment sm-sr -n m2m-rsp-sim --limits=cpu=100m,memory=128Mi --requests=cpu=50m,memory=64Mi
        $KUBECTL set resources statefulset euicc -n m2m-rsp-sim --limits=cpu=50m,memory=64Mi --requests=cpu=25m,memory=32Mi
        # Set single worker for all services
        $KUBECTL set env deployment/sm-dp -n m2m-rsp-sim UVICORN_WORKERS=1
        $KUBECTL set env deployment/sm-sr -n m2m-rsp-sim UVICORN_WORKERS=1
        $KUBECTL set env statefulset/euicc -n m2m-rsp-sim UVICORN_WORKERS=1
        ;;
    B)
        # Embedded gateway: 1 CPU, 1G for DP; 0.5 CPU, 512M for SR/eUICC
        # Single worker for fair comparison (stateful session management)
        echo "  Profile B: Embedded Gateway (0.5-1 CPU, 512Mi-1Gi RAM, 1 worker)"
        $KUBECTL set resources deployment sm-dp -n m2m-rsp-sim --limits=cpu=1,memory=1Gi --requests=cpu=500m,memory=512Mi
        $KUBECTL set resources deployment sm-sr -n m2m-rsp-sim --limits=cpu=500m,memory=512Mi --requests=cpu=250m,memory=256Mi
        $KUBECTL set resources statefulset euicc -n m2m-rsp-sim --limits=cpu=500m,memory=512Mi --requests=cpu=250m,memory=256Mi
        $KUBECTL set env deployment/sm-dp -n m2m-rsp-sim UVICORN_WORKERS=1
        $KUBECTL set env deployment/sm-sr -n m2m-rsp-sim UVICORN_WORKERS=1
        $KUBECTL set env statefulset/euicc -n m2m-rsp-sim UVICORN_WORKERS=1
        ;;
    C)
        # Edge server: 2 CPU, 4G for DP; 2 CPU, 2G for SR; 1 CPU, 1G for eUICC
        # Single worker for fair comparison (stateful session management)
        echo "  Profile C: Edge Server (1-2 CPU, 1-4Gi RAM, 1 worker)"
        $KUBECTL set resources deployment sm-dp -n m2m-rsp-sim --limits=cpu=2,memory=4Gi --requests=cpu=1,memory=2Gi
        $KUBECTL set resources deployment sm-sr -n m2m-rsp-sim --limits=cpu=2,memory=2Gi --requests=cpu=1,memory=1Gi
        $KUBECTL set resources statefulset euicc -n m2m-rsp-sim --limits=cpu=1,memory=1Gi --requests=cpu=500m,memory=512Mi
        $KUBECTL set env deployment/sm-dp -n m2m-rsp-sim UVICORN_WORKERS=1
        $KUBECTL set env deployment/sm-sr -n m2m-rsp-sim UVICORN_WORKERS=1
        $KUBECTL set env statefulset/euicc -n m2m-rsp-sim UVICORN_WORKERS=1
        ;;
    D)
        # Cloud: 4 CPU, 8G for DP; 4 CPU, 4G for SR; 2 CPU, 2G for eUICC
        # Single worker for fair comparison (stateful session management)
        echo "  Profile D: Cloud (2-4 CPU, 2-8Gi RAM, 1 worker)"
        $KUBECTL set resources deployment sm-dp -n m2m-rsp-sim --limits=cpu=4,memory=8Gi --requests=cpu=2,memory=4Gi
        $KUBECTL set resources deployment sm-sr -n m2m-rsp-sim --limits=cpu=4,memory=4Gi --requests=cpu=2,memory=2Gi
        $KUBECTL set resources statefulset euicc -n m2m-rsp-sim --limits=cpu=2,memory=2Gi --requests=cpu=1,memory=1Gi
        $KUBECTL set env deployment/sm-dp -n m2m-rsp-sim UVICORN_WORKERS=1
        $KUBECTL set env deployment/sm-sr -n m2m-rsp-sim UVICORN_WORKERS=1
        $KUBECTL set env statefulset/euicc -n m2m-rsp-sim UVICORN_WORKERS=1
        ;;
    *)
        echo "  Unknown hardware profile: $HARDWARE_PROFILE (using defaults)"
        ;;
esac

echo "[2.5] Deploying Prometheus..."
$KUBECTL apply -f "$K8S_DIR/05-prometheus.yaml"

echo "[2.6] Setting up orchestrator RBAC..."
$KUBECTL apply -f "$K8S_DIR/06-orchestrator-rbac.yaml"

echo ""
echo "=========================================="
echo "Deployment initiated!"
echo "=========================================="
echo ""
echo "Waiting for pods to become ready..."
$KUBECTL wait --for=condition=ready pod -l app=sm-dp -n m2m-rsp-sim --timeout=120s || true
$KUBECTL wait --for=condition=ready pod -l app=sm-sr -n m2m-rsp-sim --timeout=120s || true
echo "Central services (SM-DP, SM-SR) are ready."
echo ""
echo "Waiting for eUICC pods (this may take a while)..."
$KUBECTL wait --for=condition=ready pod -l app=euicc -n m2m-rsp-sim --timeout=300s || true
echo ""

# Show status
echo "Current status:"
$KUBECTL get pods -n m2m-rsp-sim

echo ""
echo "=========================================="
echo "Setup complete!"
echo "=========================================="
echo ""
echo "Next steps:"
echo "  1. Check pod status:    kubectl get pods -n m2m-rsp-sim"
echo "  2. View logs:           kubectl logs -l app=sm-dp -n m2m-rsp-sim"
echo "  3. Run simulation:      ./run-simulation-macos.sh --iterations 10"
echo "  4. Access Prometheus:   kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim"
echo "  5. Teardown:            ./teardown-macos.sh"
echo ""

