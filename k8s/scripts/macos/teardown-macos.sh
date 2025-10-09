#!/usr/bin/env bash
#
# teardown-macos.sh
# -----------------
# Remove all M2M RSP simulation resources from Kubernetes on macOS
# Compatible with Docker Desktop, minikube, and kind
#
# Usage:
#   ./teardown-macos.sh [--force]

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
K8S_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

# Detect Kubernetes environment on macOS
KUBECTL="kubectl"
FORCE=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --force|-f)
            FORCE=true
            shift
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

echo "=========================================="
echo "M2M RSP Simulation - macOS Teardown"
echo "=========================================="
echo ""

# Check if kubectl is available
if ! command -v kubectl &> /dev/null; then
    echo "Error: kubectl not found. Please install kubectl first."
    exit 1
fi

# Check if Docker is running (required for Docker Desktop)
if ! docker info &> /dev/null; then
    echo "Warning: Docker is not running. Some cleanup steps may fail."
    echo ""
fi

# Detect Kubernetes context
CURRENT_CONTEXT=$(kubectl config current-context 2>/dev/null || echo "none")
echo "Current Kubernetes context: $CURRENT_CONTEXT"
echo ""

# Interactive confirmation unless --force flag is used
if [ "$FORCE" = false ]; then
    read -p "This will delete all resources in namespace 'm2m-rsp-sim'. Continue? (y/N) " -n 1 -r
    echo
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        echo "Aborted."
        exit 0
    fi
else
    echo "Force mode: Proceeding without confirmation..."
fi

echo ""
echo "=========================================="
echo "Removing Kubernetes Resources"
echo "=========================================="

# Delete orchestrator jobs
echo "Deleting orchestrator jobs..."
$KUBECTL delete jobs -l app=orchestrator -n m2m-rsp-sim --ignore-not-found=true && echo "  ✓ Jobs deleted" || echo "  - No jobs found"

# Delete deployments and statefulsets
echo ""
echo "Deleting deployments and services..."
$KUBECTL delete -f "$K8S_DIR/04-euicc.yaml" --ignore-not-found=true && echo "  ✓ eUICC resources deleted" || true
$KUBECTL delete -f "$K8S_DIR/03-sm-sr.yaml" --ignore-not-found=true && echo "  ✓ SM-SR resources deleted" || true
$KUBECTL delete -f "$K8S_DIR/02-sm-dp.yaml" --ignore-not-found=true && echo "  ✓ SM-DP resources deleted" || true
$KUBECTL delete -f "$K8S_DIR/05-prometheus.yaml" --ignore-not-found=true && echo "  ✓ Prometheus resources deleted" || true
$KUBECTL delete -f "$K8S_DIR/06-orchestrator-rbac.yaml" --ignore-not-found=true && echo "  ✓ Orchestrator RBAC deleted" || true

# Delete configmaps
echo ""
echo "Deleting configmaps..."
$KUBECTL delete configmap m2m-rsp-config -n m2m-rsp-sim --ignore-not-found=true && echo "  ✓ m2m-rsp-config deleted" || true
$KUBECTL delete configmap prometheus-config -n m2m-rsp-sim --ignore-not-found=true && echo "  ✓ prometheus-config deleted" || true

# Delete persistent volume claims (if any)
echo ""
echo "Deleting persistent volume claims..."
$KUBECTL delete pvc -n m2m-rsp-sim --all --ignore-not-found=true && echo "  ✓ PVCs deleted" || echo "  - No PVCs found"

# Delete namespace (this will cascade delete everything remaining)
echo ""
echo "Deleting namespace..."
$KUBECTL delete namespace m2m-rsp-sim --ignore-not-found=true && echo "  ✓ Namespace deleted" || echo "  - Namespace not found"

echo ""
echo "=========================================="
echo "Cleaning Up Docker Resources"
echo "=========================================="

if docker info &> /dev/null; then
    # Remove Docker images
    echo "Removing Docker images..."
    docker rmi docker.io/m2m-rsp/sm-dp:latest 2>/dev/null && echo "  ✓ Removed sm-dp image" || echo "  - sm-dp image not found"
    docker rmi docker.io/m2m-rsp/sm-sr:latest 2>/dev/null && echo "  ✓ Removed sm-sr image" || echo "  - sm-sr image not found"
    docker rmi docker.io/m2m-rsp/euicc:latest 2>/dev/null && echo "  ✓ Removed euicc image" || echo "  - euicc image not found"
    docker rmi docker.io/m2m-rsp/orchestrator:latest 2>/dev/null && echo "  ✓ Removed orchestrator image" || echo "  - orchestrator image not found"

    # Also remove with localhost prefix (common in Docker Desktop)
    docker rmi localhost/m2m-rsp/sm-dp:latest 2>/dev/null && echo "  ✓ Removed localhost sm-dp image" || true
    docker rmi localhost/m2m-rsp/sm-sr:latest 2>/dev/null && echo "  ✓ Removed localhost sm-sr image" || true
    docker rmi localhost/m2m-rsp/euicc:latest 2>/dev/null && echo "  ✓ Removed localhost euicc image" || true
    docker rmi localhost/m2m-rsp/orchestrator:latest 2>/dev/null && echo "  ✓ Removed localhost orchestrator image" || true

    # Stop and remove any running containers with m2m in the name
    echo ""
    echo "Stopping and removing Docker containers..."
    CONTAINERS=$(docker ps -a --filter "name=m2m" --format "{{.Names}}" 2>/dev/null)
    if [ -n "$CONTAINERS" ]; then
        echo "$CONTAINERS" | while read -r container; do
            docker stop "$container" 2>/dev/null && echo "  ✓ Stopped $container" || true
            docker rm "$container" 2>/dev/null && echo "  ✓ Removed $container" || true
        done
    else
        echo "  - No m2m containers found"
    fi

    # Clean up volumes
    echo ""
    echo "Removing Docker volumes..."
    VOLUMES=$(docker volume ls -q --filter "name=m2m" 2>/dev/null)
    if [ -n "$VOLUMES" ]; then
        echo "$VOLUMES" | while read -r volume; do
            docker volume rm "$volume" 2>/dev/null && echo "  ✓ Removed volume $volume" || true
        done
    else
        echo "  - No m2m volumes found"
    fi

    # Clean up dangling images
    echo ""
    echo "Cleaning up dangling images..."
    docker image prune -f &>/dev/null && echo "  ✓ Removed dangling images" || true

    # Clean up unused networks
    echo ""
    echo "Cleaning up unused networks..."
    docker network prune -f &>/dev/null && echo "  ✓ Removed unused networks" || true
else
    echo "  ⚠ Docker not running, skipping Docker cleanup"
fi

# minikube-specific cleanup (if applicable)
if command -v minikube &> /dev/null; then
    echo ""
    echo "=========================================="
    echo "Minikube Cleanup"
    echo "=========================================="
    
    if minikube status &> /dev/null; then
        echo "Removing images from minikube cache..."
        minikube image rm docker.io/m2m-rsp/sm-dp:latest 2>/dev/null && echo "  ✓ Removed sm-dp from minikube" || true
        minikube image rm docker.io/m2m-rsp/sm-sr:latest 2>/dev/null && echo "  ✓ Removed sm-sr from minikube" || true
        minikube image rm docker.io/m2m-rsp/euicc:latest 2>/dev/null && echo "  ✓ Removed euicc from minikube" || true
        minikube image rm docker.io/m2m-rsp/orchestrator:latest 2>/dev/null && echo "  ✓ Removed orchestrator from minikube" || true
    else
        echo "  - Minikube not running"
    fi
fi

echo ""
echo "=========================================="
echo "Teardown Complete!"
echo "=========================================="
echo ""
echo "All M2M RSP simulation resources have been removed:"
echo "  ✓ Kubernetes resources (pods, services, deployments)"
echo "  ✓ Namespace 'm2m-rsp-sim'"
echo "  ✓ Docker images and containers"
echo "  ✓ Docker volumes and networks"
if command -v minikube &> /dev/null && minikube status &> /dev/null; then
    echo "  ✓ Minikube cached images"
fi
echo ""
echo "Next steps:"
echo "  • Run ./setup.sh to recreate the environment"
echo "  • Check 'kubectl get namespaces' to verify cleanup"
echo "  • Run 'docker system df' to check disk usage"
echo ""

