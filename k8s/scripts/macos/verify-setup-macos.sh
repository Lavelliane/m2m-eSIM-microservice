#!/usr/bin/env bash
#
# verify-setup-macos.sh
# ---------------------
# Verify that the M2M RSP simulation is properly deployed and healthy on macOS
#
# Usage:
#   ./verify-setup-macos.sh

set -e

# Use standard kubectl
KUBECTL="kubectl"

echo "=========================================="
echo "M2M RSP Simulation - macOS Health Check"
echo "=========================================="
echo ""

# Check if kubectl is available
if ! command -v kubectl &> /dev/null; then
    echo "❌ kubectl not found"
    echo "   Install: brew install kubectl"
    echo "   Or enable Kubernetes in Docker Desktop"
    exit 1
fi
echo "✓ kubectl found"

# Check if Docker is running
if ! docker info &> /dev/null; then
    echo "⚠ Docker is not running"
    echo "  Please start Docker Desktop"
else
    echo "✓ Docker is running"
fi

# Detect Kubernetes environment
if command -v minikube &> /dev/null && minikube status &> /dev/null; then
    echo "✓ Kubernetes: minikube"
elif command -v kind &> /dev/null && kind get clusters 2>/dev/null | grep -q .; then
    CLUSTER=$(kind get clusters | head -n1)
    echo "✓ Kubernetes: kind ($CLUSTER)"
elif kubectl config current-context 2>/dev/null | grep -q "docker-desktop"; then
    echo "✓ Kubernetes: Docker Desktop"
else
    CONTEXT=$(kubectl config current-context 2>/dev/null || echo "none")
    echo "✓ Kubernetes context: $CONTEXT"
fi

# Check namespace
if ! $KUBECTL get namespace m2m-rsp-sim &> /dev/null; then
    echo "❌ Namespace 'm2m-rsp-sim' not found"
    echo "   Run: ./setup-macos.sh"
    exit 1
fi
echo "✓ Namespace exists"

# Check deployments
echo ""
echo "Checking deployments..."
for deployment in sm-dp sm-sr prometheus; do
    if $KUBECTL get deployment $deployment -n m2m-rsp-sim &> /dev/null; then
        ready=$($KUBECTL get deployment $deployment -n m2m-rsp-sim -o jsonpath='{.status.readyReplicas}')
        desired=$($KUBECTL get deployment $deployment -n m2m-rsp-sim -o jsonpath='{.spec.replicas}')
        if [ "$ready" = "$desired" ] && [ -n "$ready" ]; then
            echo "  ✓ $deployment: $ready/$desired ready"
        else
            echo "  ⚠ $deployment: $ready/$desired ready"
        fi
    else
        echo "  ❌ $deployment: not found"
    fi
done

# Check statefulset
echo ""
echo "Checking eUICC StatefulSet..."
if $KUBECTL get statefulset euicc -n m2m-rsp-sim &> /dev/null; then
    ready=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.status.readyReplicas}')
    desired=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.spec.replicas}')
    if [ "$ready" = "$desired" ] && [ -n "$ready" ]; then
        echo "  ✓ euicc: $ready/$desired ready"
    else
        echo "  ⚠ euicc: $ready/$desired ready (may still be starting)"
    fi
else
    echo "  ❌ euicc: not found"
fi

# Check services
echo ""
echo "Checking services..."
for service in sm-dp sm-sr euicc-headless prometheus; do
    if $KUBECTL get service $service -n m2m-rsp-sim &> /dev/null; then
        echo "  ✓ $service"
    else
        echo "  ❌ $service: not found"
    fi
done

# Check configmaps
echo ""
echo "Checking configmaps..."
for cm in m2m-rsp-config prometheus-config; do
    if $KUBECTL get configmap $cm -n m2m-rsp-sim &> /dev/null; then
        echo "  ✓ $cm"
    else
        echo "  ❌ $cm: not found"
    fi
done

# Get pod details
echo ""
echo "=========================================="
echo "Pod Status:"
echo "=========================================="
$KUBECTL get pods -n m2m-rsp-sim

# Check for errors
echo ""
echo "Checking for pod errors..."
error_count=$($KUBECTL get pods -n m2m-rsp-sim --field-selector=status.phase!=Running,status.phase!=Succeeded 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')

if [ "$error_count" -eq 0 ]; then
    echo "✓ No pods in error state"
else
    echo "⚠ $error_count pod(s) not in Running state"
    $KUBECTL get pods -n m2m-rsp-sim --field-selector=status.phase!=Running,status.phase!=Succeeded
fi

# Test connectivity
echo ""
echo "=========================================="
echo "Connectivity Tests:"
echo "=========================================="

# Port-forward test
echo "Testing service accessibility..."
$KUBECTL port-forward svc/sm-dp 18001:8001 -n m2m-rsp-sim >/dev/null 2>&1 &
PF_PID=$!
sleep 2

if curl -s http://localhost:18001/metrics > /dev/null 2>&1; then
    echo "  ✓ SM-DP accessible on port 8001"
else
    echo "  ❌ SM-DP not accessible"
fi

kill $PF_PID 2>/dev/null || true

# Check resource limits for hardware profile detection
echo ""
echo "=========================================="
echo "Hardware Profile Detection:"
echo "=========================================="
CPU_LIMIT=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.cpu}' 2>/dev/null || echo "unknown")
MEM_LIMIT=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || echo "unknown")
WORKERS=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].env[?(@.name=="UVICORN_WORKERS")].value}' 2>/dev/null || echo "unknown")

echo "eUICC resources:"
echo "  CPU Limit:    $CPU_LIMIT"
echo "  Memory Limit: $MEM_LIMIT"
echo "  Workers:      $WORKERS"

# Detect profile
if [ "$CPU_LIMIT" = "50m" ]; then
    echo "  Profile:      A (Constrained IoT)"
elif [ "$CPU_LIMIT" = "500m" ]; then
    echo "  Profile:      B (Embedded Gateway)"
elif [ "$CPU_LIMIT" = "1" ]; then
    echo "  Profile:      C (Edge Server)"
elif [ "$CPU_LIMIT" = "2" ]; then
    echo "  Profile:      D (Cloud)"
else
    echo "  Profile:      Unknown or Custom"
fi

# Summary
echo ""
echo "=========================================="
echo "Summary"
echo "=========================================="

all_ready=$($KUBECTL get pods -n m2m-rsp-sim --no-headers 2>/dev/null | grep "1/1.*Running" | wc -l | tr -d ' ')
total_pods=$($KUBECTL get pods -n m2m-rsp-sim --no-headers 2>/dev/null | wc -l | tr -d ' ')

if [ "$all_ready" -eq "$total_pods" ] && [ "$total_pods" -gt 0 ]; then
    echo "✅ All systems operational ($all_ready/$total_pods pods ready)"
    echo ""
    echo "Ready to run simulation:"
    echo "  ./run-simulation-macos.sh --iterations 10"
    echo ""
    echo "Access Prometheus:"
    echo "  kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim"
    echo ""
    echo "Monitor resources:"
    echo "  kubectl top pods -n m2m-rsp-sim"
    exit 0
else
    echo "⚠️ System not fully ready ($all_ready/$total_pods pods ready)"
    echo ""
    echo "Wait for pods to start:"
    echo "  kubectl get pods -n m2m-rsp-sim -w"
    echo ""
    echo "Check logs if pods fail:"
    echo "  kubectl logs -l app=sm-dp -n m2m-rsp-sim"
    exit 1
fi

