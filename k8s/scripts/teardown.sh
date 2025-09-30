#!/usr/bin/env bash
#
# teardown.sh
# -----------
# Remove all M2M RSP simulation resources from Kubernetes
#
# Usage:
#   ./teardown.sh

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
K8S_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

# Detect Kubernetes environment
KUBCTL="kubectl"
if command -v microk8s &> /dev/null && microk8s status &> /dev/null; then
    KUBECTL="microk8s kubectl"
fi

echo "=========================================="
echo "M2M RSP Simulation - Kubernetes Teardown"
echo "=========================================="
echo ""

read -p "This will delete all resources in namespace 'm2m-rsp-sim'. Continue? (y/N) " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Aborted."
    exit 0
fi

echo ""
echo "Deleting all resources..."

# Delete orchestrator jobs
$KUBECTL delete jobs -l app=orchestrator -n m2m-rsp-sim --ignore-not-found=true

# Delete deployments and statefulsets
$KUBECTL delete -f "$K8S_DIR/04-euicc.yaml" --ignore-not-found=true
$KUBECTL delete -f "$K8S_DIR/03-sm-sr.yaml" --ignore-not-found=true
$KUBECTL delete -f "$K8S_DIR/02-sm-dp.yaml" --ignore-not-found=true
$KUBECTL delete -f "$K8S_DIR/05-prometheus.yaml" --ignore-not-found=true
$KUBECTL delete -f "$K8S_DIR/06-orchestrator-rbac.yaml" --ignore-not-found=true

# Delete configmaps
$KUBECTL delete configmap m2m-rsp-config -n m2m-rsp-sim --ignore-not-found=true
$KUBECTL delete configmap prometheus-config -n m2m-rsp-sim --ignore-not-found=true

# Delete namespace (this will cascade delete everything)
$KUBECTL delete namespace m2m-rsp-sim --ignore-not-found=true

echo ""
echo "=========================================="
echo "Cleaning Up Docker Resources"
echo "=========================================="

# Remove Docker images
echo "Removing Docker images..."
docker rmi docker.io/m2m-rsp/sm-dp:latest 2>/dev/null && echo "  ✓ Removed sm-dp image" || echo "  - sm-dp image not found"
docker rmi docker.io/m2m-rsp/sm-sr:latest 2>/dev/null && echo "  ✓ Removed sm-sr image" || echo "  - sm-sr image not found"
docker rmi docker.io/m2m-rsp/euicc:latest 2>/dev/null && echo "  ✓ Removed euicc image" || echo "  - euicc image not found"
docker rmi docker.io/m2m-rsp/orchestrator:latest 2>/dev/null && echo "  ✓ Removed orchestrator image" || echo "  - orchestrator image not found"

# Stop and remove any running containers with m2m-rsp in the name
echo ""
echo "Stopping and removing Docker containers..."
CONTAINERS=$(docker ps -a --filter "name=m2m" --format "{{.Names}}" 2>/dev/null)
if [ -n "$CONTAINERS" ]; then
    echo "$CONTAINERS" | while read container; do
        docker stop "$container" 2>/dev/null && echo "  ✓ Stopped $container"
        docker rm "$container" 2>/dev/null && echo "  ✓ Removed $container"
    done
else
    echo "  - No m2m containers found"
fi

# Remove images from microk8s if applicable
if command -v microk8s &> /dev/null && microk8s status &> /dev/null; then
    echo ""
    echo "Removing images from microk8s..."
    microk8s ctr images rm docker.io/m2m-rsp/sm-dp:latest 2>/dev/null && echo "  ✓ Removed sm-dp from microk8s" || true
    microk8s ctr images rm docker.io/m2m-rsp/sm-sr:latest 2>/dev/null && echo "  ✓ Removed sm-sr from microk8s" || true
    microk8s ctr images rm docker.io/m2m-rsp/euicc:latest 2>/dev/null && echo "  ✓ Removed euicc from microk8s" || true
    microk8s ctr images rm docker.io/m2m-rsp/orchestrator:latest 2>/dev/null && echo "  ✓ Removed orchestrator from microk8s" || true
fi

# Clean up dangling images
echo ""
echo "Cleaning up dangling images..."
docker image prune -f &>/dev/null && echo "  ✓ Removed dangling images"

echo ""
echo "=========================================="
echo "Teardown complete!"
echo "=========================================="
echo ""
echo "All M2M RSP simulation resources have been removed:"
echo "  ✓ Kubernetes resources (pods, services, deployments)"
echo "  ✓ Docker images"
echo "  ✓ Docker containers"
echo "  ✓ Kubernetes images (if microk8s)"
echo ""
