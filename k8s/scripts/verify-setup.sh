#!/usr/bin/env bash
#
# verify-setup.sh
# ---------------
# Verify that the M2M RSP simulation is properly deployed and healthy
#
# Usage:
#   ./verify-setup.sh

set -e

# Detect Kubernetes environment
KUBCTL="kubectl"
if command -v microk8s &> /dev/null && microk8s status &> /dev/null; then
    KUBECTL="microk8s kubectl"
    echo "Using: microk8s kubectl"
elif command -v $KUBECTL &> /dev/null; then
    KUBECTL="kubectl"
    echo "Using: kubectl"
fi

echo "=========================================="
echo "M2M RSP Simulation - Health Check"
echo "=========================================="
echo ""

# Check Kubernetes
if [ -z "$KUBECTL" ]; then
    echo "❌ No Kubernetes environment found"
    exit 1
fi
echo "✓ Kubernetes environment found: $KUBECTL"

# Check namespace
if ! $KUBECTL get namespace m2m-rsp-sim &> /dev/null; then
    echo "❌ Namespace 'm2m-rsp-sim' not found"
    echo "   Run: ./setup.sh"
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
        if [ "$ready" = "$desired" ]; then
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
    if [ "$ready" = "$desired" ]; then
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
error_count=$($KUBECTL get pods -n m2m-rsp-sim --field-selector=status.phase!=Running,status.phase!=Succeeded 2>/dev/null | tail -n +2 | wc -l)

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

# Summary
echo ""
echo "=========================================="
echo "Summary"
echo "=========================================="

all_ready=$($KUBECTL get pods -n m2m-rsp-sim --no-headers 2>/dev/null | grep "1/1.*Running" | wc -l)
total_pods=$($KUBECTL get pods -n m2m-rsp-sim --no-headers 2>/dev/null | wc -l)

if [ "$all_ready" -eq "$total_pods" ] && [ "$total_pods" -gt 0 ]; then
    echo "✅ All systems operational ($all_ready/$total_pods pods ready)"
    echo ""
    echo "Ready to run simulation:"
    echo "  ./run-simulation.sh --iterations 10"
    echo ""
    echo "Access Prometheus:"
    echo "  $KUBECTL port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim"
    exit 0
else
    echo "⚠️ System not fully ready ($all_ready/$total_pods pods ready)"
    echo ""
    echo "Wait for pods to start:"
    echo "  $KUBECTL get pods -n m2m-rsp-sim -w"
    echo ""
    echo "Check logs if pods fail:"
    echo "  $KUBECTL logs -l app=sm-dp -n m2m-rsp-sim"
    exit 1
fi
