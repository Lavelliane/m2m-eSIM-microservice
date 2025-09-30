#!/usr/bin/env bash
#
# run-simulation.sh
# -----------------
# Run a fleet simulation using the orchestrator
#
# Usage:
#   ./run-simulation.sh [--iterations N] [--use-pfs true|false]

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
K8S_DIR=$(cd "$SCRIPT_DIR/.." && pwd)

# Detect Kubernetes environment
KUBCTL="kubectl"
if command -v microk8s &> /dev/null && microk8s status &> /dev/null; then
    KUBECTL="microk8s kubectl"
fi

# Default values
ITERATIONS=10
USE_PFS="false"
TIMEOUT=30

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --iterations)
            ITERATIONS="$2"
            shift 2
            ;;
        --use-pfs)
            USE_PFS="$2"
            shift 2
            ;;
        --timeout)
            TIMEOUT="$2"
            shift 2
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --iterations N     Number of provisioning iterations (default: 10)"
            echo "  --use-pfs BOOL     Use Perfect Forward Secrecy: true/false (default: false)"
            echo "  --timeout N        Timeout per provisioning attempt in seconds (default: 30)"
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
echo "M2M RSP Fleet Simulation"
echo "=========================================="
echo "Iterations:  $ITERATIONS"
echo "Use PFS:     $USE_PFS"
echo "Timeout:     ${TIMEOUT}s per attempt"
echo "=========================================="
echo ""

# Check if namespace exists
if ! $KUBECTL get namespace m2m-rsp-sim &> /dev/null; then
    echo "ERROR: Namespace 'm2m-rsp-sim' not found."
    echo "Please run ./setup.sh first."
    exit 1
fi

# Count eUICC pods
EUICC_COUNT=$($KUBECTL get pods -n m2m-rsp-sim -l app=euicc --no-headers 2>/dev/null | wc -l)
echo "Found $EUICC_COUNT eUICC pods"

if [ "$EUICC_COUNT" -eq 0 ]; then
    echo "ERROR: No eUICC pods found. Please run ./setup.sh first."
    exit 1
fi

# Delete previous job if exists
$KUBECTL delete job euicc-fleet-test -n m2m-rsp-sim --ignore-not-found=true 2>/dev/null || true
sleep 2

# Create and run orchestrator job
echo "Starting orchestrator job..."
cat <<EOF | $KUBECTL apply -f -
apiVersion: batch/v1
kind: Job
metadata:
  name: euicc-fleet-test
  namespace: m2m-rsp-sim
spec:
  ttlSecondsAfterFinished: 3600
  template:
    spec:
      serviceAccountName: euicc-orchestrator
      restartPolicy: Never
      containers:
      - name: orchestrator
        image: docker.io/m2m-rsp/orchestrator:latest
        imagePullPolicy: Never
        env:
        - name: K8S_NAMESPACE
          value: "m2m-rsp-sim"
        - name: ITERATIONS
          value: "$ITERATIONS"
        - name: USE_PFS
          value: "$USE_PFS"
        - name: TIMEOUT
          value: "$TIMEOUT"
        - name: OUTPUT_DIR
          value: "/data"
        volumeMounts:
        - name: data
          mountPath: /data
      volumes:
      - name: data
        hostPath:
          path: /tmp/m2m-rsp-results
          type: DirectoryOrCreate
EOF

echo ""
echo "Waiting for job to start..."

# Wait for pod to be created (up to 30 seconds)
for i in {1..30}; do
    POD_NAME=$($KUBECTL get pods -n m2m-rsp-sim -l job-name=euicc-fleet-test --no-headers -o custom-columns=":metadata.name" 2>/dev/null | head -n1)
    if [ -n "$POD_NAME" ]; then
        break
    fi
    sleep 1
done

if [ -z "$POD_NAME" ]; then
    echo "ERROR: Orchestrator pod not found after 30 seconds"
    echo "Checking job status..."
    $KUBECTL describe job euicc-fleet-test -n m2m-rsp-sim
    exit 1
fi

echo "Found orchestrator pod: $POD_NAME"
echo "Waiting for pod to start..."

# Wait for pod to be running or completed
$KUBECTL wait --for=condition=Ready pod/$POD_NAME -n m2m-rsp-sim --timeout=60s 2>/dev/null || true

echo "Following logs..."
echo ""
echo "=========================================="
echo ""

# Follow logs (will show logs even if pod completes quickly)
$KUBECTL logs -f "$POD_NAME" -n m2m-rsp-sim 2>/dev/null || $KUBECTL logs "$POD_NAME" -n m2m-rsp-sim

echo ""
echo "=========================================="
echo "Simulation complete!"
echo "=========================================="
echo ""
echo "Results saved to: /tmp/m2m-rsp-results/"
echo ""
echo "Available files:"
ls -lh /tmp/m2m-rsp-results/ 2>/dev/null || echo "  (No files found - check logs above for errors)"
echo ""
echo "To view results:"
echo "  cat /tmp/m2m-rsp-results/*.csv"
echo "  cat /tmp/m2m-rsp-results/*.json | jq ."
echo ""
echo "To view Prometheus metrics:"
echo "  $KUBECTL port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim"
echo ""
