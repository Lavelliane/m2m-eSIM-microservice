#!/usr/bin/env bash
#
# collect-metrics.sh
# ------------------
# Collect Prometheus metrics from all pods and export to CSV
#
# Usage:
#   ./collect-metrics.sh [--output DIR]

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
OUTPUT_DIR="$SCRIPT_DIR/../../data/k8s-metrics"

# Detect Kubernetes environment
KUBCTL="kubectl"
if command -v microk8s &> /dev/null && microk8s status &> /dev/null; then
    KUBECTL="microk8s kubectl"
fi

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --output)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --output DIR    Output directory (default: ../../data/k8s-metrics)"
            echo ""
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

mkdir -p "$OUTPUT_DIR"

echo "=========================================="
echo "Collecting Prometheus Metrics"
echo "=========================================="
echo "Output directory: $OUTPUT_DIR"
echo ""

# Port-forward Prometheus in background
echo "Setting up port-forward to Prometheus..."
$KUBECTL port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim > /dev/null 2>&1 &
PF_PID=$!
sleep 3

# Cleanup function
cleanup() {
    echo "Stopping port-forward..."
    kill $PF_PID 2>/dev/null || true
}
trap cleanup EXIT

# Export timestamp
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# Collect metrics using curl and Python
echo "Fetching metrics from Prometheus..."

# Query for SM-DP CPU usage
curl -s "http://localhost:9090/api/v1/query?query=rate(process_cpu_seconds_total{job=\"sm-dp\"}[5m])" \
    > "$OUTPUT_DIR/sm_dp_cpu_$TIMESTAMP.json"

# Query for SM-SR CPU usage
curl -s "http://localhost:9090/api/v1/query?query=rate(process_cpu_seconds_total{job=\"sm-sr\"}[5m])" \
    > "$OUTPUT_DIR/sm_sr_cpu_$TIMESTAMP.json"

# Query for eUICC CPU usage
curl -s "http://localhost:9090/api/v1/query?query=rate(process_cpu_seconds_total{job=\"euicc\"}[5m])" \
    > "$OUTPUT_DIR/euicc_cpu_$TIMESTAMP.json"

# Query for memory usage
curl -s "http://localhost:9090/api/v1/query?query=process_resident_memory_bytes" \
    > "$OUTPUT_DIR/memory_all_$TIMESTAMP.json"

# Query for latency histograms
for phase in es3 es5 es8 activate; do
    curl -s "http://localhost:9090/api/v1/query?query=histogram_quantile(0.95,rate(rsp_${phase}_duration_seconds_bucket[5m]))" \
        > "$OUTPUT_DIR/${phase}_p95_$TIMESTAMP.json"
done

echo ""
echo "Metrics collected successfully!"
echo "Files saved to: $OUTPUT_DIR"
echo ""
echo "To analyze metrics, use Python script:"
echo "  python3 ../scripts/analyze_k8s_metrics.py --input $OUTPUT_DIR"
echo ""
