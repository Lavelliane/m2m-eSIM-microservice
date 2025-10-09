#!/usr/bin/env bash
#
# collect-metrics-macos.sh
# ------------------------
# Collect comprehensive Prometheus metrics and consolidate into 3 CSV files
# One file per entity: SM-DP, SM-SR, and eUICCs
# Automatically detects hardware profile, PFS, and network settings
#
# Usage:
#   ./collect-metrics-macos.sh [--output DIR] [--unique-id ID]

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
OUTPUT_DIR="$SCRIPT_DIR/../../../data/metrics"

# Use standard kubectl
KUBECTL="kubectl"

# Generate unique ID (default: timestamp-based)
UNIQUE_ID=$(date +%Y%m%d_%H%M%S)_$$
HARDWARE_PROFILE="unknown"
PFS_STATUS="unknown"
NETWORK_PROFILE="unknown"

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --output)
            OUTPUT_DIR="$2"
            shift 2
            ;;
        --unique-id)
            UNIQUE_ID="$2"
            shift 2
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --output DIR      Output directory (default: ../../../data/metrics)"
            echo "  --unique-id ID    Unique identifier (default: auto-generated)"
            echo ""
            echo "Output Format:"
            echo "  <DATE>_<ID>_profile-<X>_<pfs|no-pfs>_network-<profile>_<entity>.csv"
            echo ""
            echo "Entities: smdp, smsr, euicc"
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
echo "M2M RSP Metrics Collection (macOS)"
echo "=========================================="
echo "Output directory: $OUTPUT_DIR"
echo "Unique ID:        $UNIQUE_ID"
echo ""

# Check if kubectl is available
if ! command -v kubectl &> /dev/null; then
    echo "ERROR: kubectl not found. Please install kubectl first."
    exit 1
fi

# Check if namespace exists
if ! $KUBECTL get namespace m2m-rsp-sim &> /dev/null; then
    echo "ERROR: Namespace 'm2m-rsp-sim' not found."
    echo "Please run ./setup-macos.sh first."
    exit 1
fi

# Auto-detect hardware profile
echo "Detecting configuration..."
CPU_LIMIT=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.cpu}' 2>/dev/null || echo "unknown")
MEM_LIMIT=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || echo "unknown")

# Determine hardware profile based on eUICC CPU limit
case "$CPU_LIMIT" in
    "50m")
        HARDWARE_PROFILE="A"
        ;;
    "500m")
        HARDWARE_PROFILE="B"
        ;;
    "1")
        HARDWARE_PROFILE="C"
        ;;
    "2")
        HARDWARE_PROFILE="D"
        ;;
    *)
        HARDWARE_PROFILE="custom"
        ;;
esac

# Auto-detect PFS setting from configmap
PFS_DEFAULT=$($KUBECTL get configmap m2m-rsp-config -n m2m-rsp-sim -o jsonpath='{.data.RSP_USE_PFS_DEFAULT}' 2>/dev/null || echo "false")
if [ "$PFS_DEFAULT" = "true" ]; then
    PFS_STATUS="pfs"
else
    PFS_STATUS="no-pfs"
fi

# Auto-detect network profile
NETWORK_PROFILE=$($KUBECTL get configmap m2m-rsp-config -n m2m-rsp-sim -o jsonpath='{.data.NETWORK_PROFILE}' 2>/dev/null || echo "none")
if [ -z "$NETWORK_PROFILE" ] || [ "$NETWORK_PROFILE" = "null" ]; then
    NETWORK_PROFILE="none"
fi

echo "  Hardware Profile: $HARDWARE_PROFILE (CPU: $CPU_LIMIT, Memory: $MEM_LIMIT)"
echo "  PFS Setting:      $PFS_STATUS"
echo "  Network Profile:  $NETWORK_PROFILE"
echo ""

# Generate base filename
TIMESTAMP=$(date +%Y%m%d_%H%M%S)
BASE_FILENAME="${TIMESTAMP}_${UNIQUE_ID}_profile-${HARDWARE_PROFILE}_${PFS_STATUS}_network-${NETWORK_PROFILE}"

# Port-forward Prometheus in background
echo "Setting up port-forward to Prometheus..."
$KUBECTL port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim > /dev/null 2>&1 &
PF_PID=$!
echo "Waiting for Prometheus to be ready and scrape recent data..."
sleep 15

# Cleanup function
cleanup() {
    echo ""
    echo "Stopping port-forward..."
    kill $PF_PID 2>/dev/null || true
}
trap cleanup EXIT

# Check if Prometheus is accessible
if ! curl -s http://localhost:9090/api/v1/query?query=up > /dev/null; then
    echo "ERROR: Cannot connect to Prometheus on localhost:9090"
    echo "Make sure Prometheus is running in the cluster."
    exit 1
fi

echo "Collecting comprehensive metrics..."
echo ""

# Helper function to query Prometheus
query_prometheus() {
    local query="$1"
    curl -s "http://localhost:9090/api/v1/query?query=$(python3 -c "import urllib.parse; print(urllib.parse.quote('$query'))")" 2>/dev/null
}

# ============================================================================
# SM-DP METRICS
# ============================================================================
echo "[1/3] Collecting SM-DP metrics..."

SMDP_FILE="$OUTPUT_DIR/${BASE_FILENAME}_smdp.csv"

{
    echo "metric_type,metric_name,value,unit,pod,timestamp"
    
    # CPU Usage
    query_prometheus 'rate(process_cpu_seconds_total{job="sm-dp"}[5m])' | \
    jq -r '.data.result[] | ["cpu_usage", "cpu_rate", .value[1], "cores", (.metric.pod // "sm-dp"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Memory Usage
    query_prometheus 'process_resident_memory_bytes{job="sm-dp"}' | \
    jq -r '.data.result[] | ["memory_usage", "resident_memory", .value[1], "bytes", (.metric.pod // "sm-dp"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    query_prometheus 'process_resident_memory_bytes{job="sm-dp"}' | \
    jq -r '.data.result[] | ["memory_usage", "resident_memory_mb", (.value[1] | tonumber / 1048576 | floor | tostring), "MB", (.metric.pod // "sm-dp"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # ES5 Latency (SM-SR -> SM-DP)
    for percentile in 50 95 99; do
        query_prometheus "histogram_quantile(0.${percentile}, rate(rsp_es5_duration_seconds_bucket{job=\"sm-dp\"}[5m]))" | \
        jq -r --arg p "p${percentile}" '.data.result[] | ["latency_es5", ("latency_es5_" + $p), .value[1], "seconds", (.metric.pod // "sm-dp"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    done
    
    # HTTP Requests
    query_prometheus 'http_requests_total{job="sm-dp"}' | \
    jq -r '.data.result[] | ["http_requests", ("http_" + (.metric.method // "unknown") + "_" + (.metric.endpoint // "unknown")), .value[1], "count", (.metric.pod // "sm-dp"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Success/Failure Rates  
    query_prometheus 'rate(rsp_provisioning_total{job="sm-dp"}[5m])' | \
    jq -r '.data.result[] | ["provisioning_rate", ("provisioning_" + (.metric.status // "unknown")), .value[1], "per_sec", (.metric.pod // "sm-dp"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Throughput
    query_prometheus 'rate(rsp_provisioning_total{job="sm-dp",status="success"}[5m])' | \
    jq -r '.data.result[] | ["throughput", "successful_provisioning", .value[1], "per_sec", (.metric.pod // "sm-dp"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Errors
    query_prometheus 'rate(rsp_provisioning_total{job="sm-dp",status!="success"}[5m])' | \
    jq -r '.data.result[] | ["errors", ("error_" + (.metric.status // "unknown")), .value[1], "per_sec", (.metric.pod // "sm-dp"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Resource Limits
    SM_DP_CPU=$($KUBECTL get deployment sm-dp -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.cpu}' 2>/dev/null || echo "N/A")
    SM_DP_MEM=$($KUBECTL get deployment sm-dp -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || echo "N/A")
    echo "resource_limits,cpu_limit,$SM_DP_CPU,cpu,sm-dp,$(date +%s)"
    echo "resource_limits,memory_limit,$SM_DP_MEM,memory,sm-dp,$(date +%s)"
    
} > "$SMDP_FILE"

echo "  ✓ SM-DP metrics saved to $(basename $SMDP_FILE)"

# ============================================================================
# SM-SR METRICS
# ============================================================================
echo "[2/3] Collecting SM-SR metrics..."

SMSR_FILE="$OUTPUT_DIR/${BASE_FILENAME}_smsr.csv"

{
    echo "metric_type,metric_name,value,unit,pod,timestamp"
    
    # CPU Usage
    query_prometheus 'rate(process_cpu_seconds_total{job="sm-sr"}[5m])' | \
    jq -r '.data.result[] | ["cpu_usage", "cpu_rate", .value[1], "cores", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Memory Usage
    query_prometheus 'process_resident_memory_bytes{job="sm-sr"}' | \
    jq -r '.data.result[] | ["memory_usage", "resident_memory", .value[1], "bytes", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    query_prometheus 'process_resident_memory_bytes{job="sm-sr"}' | \
    jq -r '.data.result[] | ["memory_usage", "resident_memory_mb", (.value[1] | tonumber / 1048576 | floor | tostring), "MB", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # ES3 Latency (eUICC -> SM-SR)
    for percentile in 50 95 99; do
        query_prometheus "histogram_quantile(0.${percentile}, rate(rsp_es3_duration_seconds_bucket{job=\"sm-sr\"}[5m]))" | \
        jq -r --arg p "p${percentile}" '.data.result[] | ["latency_es3", ("latency_es3_" + $p), .value[1], "seconds", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    done
    
    # ES8 Latency (eUICC -> SM-SR -> SM-DP)
    for percentile in 50 95 99; do
        query_prometheus "histogram_quantile(0.${percentile}, rate(rsp_es8_duration_seconds_bucket{job=\"sm-sr\"}[5m]))" | \
        jq -r --arg p "p${percentile}" '.data.result[] | ["latency_es8", ("latency_es8_" + $p), .value[1], "seconds", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    done
    
    # Activate Latency
    for percentile in 50 95 99; do
        query_prometheus "histogram_quantile(0.${percentile}, rate(rsp_activate_duration_seconds_bucket{job=\"sm-sr\"}[5m]))" | \
        jq -r --arg p "p${percentile}" '.data.result[] | ["latency_activate", ("latency_activate_" + $p), .value[1], "seconds", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    done
    
    # HTTP Requests
    query_prometheus 'http_requests_total{job="sm-sr"}' | \
    jq -r '.data.result[] | ["http_requests", ("http_" + (.metric.method // "unknown") + "_" + (.metric.endpoint // "unknown")), .value[1], "count", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Success/Failure Rates
    query_prometheus 'rate(rsp_provisioning_total{job="sm-sr"}[5m])' | \
    jq -r '.data.result[] | ["provisioning_rate", ("provisioning_" + (.metric.status // "unknown")), .value[1], "per_sec", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Throughput
    query_prometheus 'rate(rsp_provisioning_total{job="sm-sr",status="success"}[5m])' | \
    jq -r '.data.result[] | ["throughput", "successful_provisioning", .value[1], "per_sec", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Errors
    query_prometheus 'rate(rsp_provisioning_total{job="sm-sr",status!="success"}[5m])' | \
    jq -r '.data.result[] | ["errors", ("error_" + (.metric.status // "unknown")), .value[1], "per_sec", (.metric.pod // "sm-sr"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Resource Limits
    SM_SR_CPU=$($KUBECTL get deployment sm-sr -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.cpu}' 2>/dev/null || echo "N/A")
    SM_SR_MEM=$($KUBECTL get deployment sm-sr -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || echo "N/A")
    echo "resource_limits,cpu_limit,$SM_SR_CPU,cpu,sm-sr,$(date +%s)"
    echo "resource_limits,memory_limit,$SM_SR_MEM,memory,sm-sr,$(date +%s)"
    
} > "$SMSR_FILE"

echo "  ✓ SM-SR metrics saved to $(basename $SMSR_FILE)"

# ============================================================================
# eUICC METRICS
# ============================================================================
echo "[3/3] Collecting eUICC metrics..."

EUICC_FILE="$OUTPUT_DIR/${BASE_FILENAME}_euicc.csv"

{
    echo "metric_type,metric_name,value,unit,pod,timestamp"
    
    # CPU Usage (all eUICC pods)
    query_prometheus 'rate(process_cpu_seconds_total{job="euicc"}[5m])' | \
    jq -r '.data.result[] | ["cpu_usage", "cpu_rate", .value[1], "cores", (.metric.pod // .metric.instance), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Memory Usage (all eUICC pods)
    query_prometheus 'process_resident_memory_bytes{job="euicc"}' | \
    jq -r '.data.result[] | ["memory_usage", "resident_memory", .value[1], "bytes", (.metric.pod // .metric.instance), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    query_prometheus 'process_resident_memory_bytes{job="euicc"}' | \
    jq -r '.data.result[] | ["memory_usage", "resident_memory_mb", (.value[1] | tonumber / 1048576 | floor | tostring), "MB", (.metric.pod // .metric.instance), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # ES3 Latency (eUICC side)
    for percentile in 50 95 99; do
        query_prometheus "histogram_quantile(0.${percentile}, rate(rsp_es3_duration_seconds_bucket{job=\"euicc\"}[5m]))" | \
        jq -r --arg p "p${percentile}" '.data.result[] | ["latency_es3", ("latency_es3_" + $p), .value[1], "seconds", (.metric.pod // "euicc"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    done
    
    # ES8 Latency (eUICC side)
    for percentile in 50 95 99; do
        query_prometheus "histogram_quantile(0.${percentile}, rate(rsp_es8_duration_seconds_bucket{job=\"euicc\"}[5m]))" | \
        jq -r --arg p "p${percentile}" '.data.result[] | ["latency_es8", ("latency_es8_" + $p), .value[1], "seconds", (.metric.pod // "euicc"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    done
    
    # Activate Latency (eUICC side)
    for percentile in 50 95 99; do
        query_prometheus "histogram_quantile(0.${percentile}, rate(rsp_activate_duration_seconds_bucket{job=\"euicc\"}[5m]))" | \
        jq -r --arg p "p${percentile}" '.data.result[] | ["latency_activate", ("latency_activate_" + $p), .value[1], "seconds", (.metric.pod // "euicc"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    done
    
    # HTTP Requests
    query_prometheus 'http_requests_total{job="euicc"}' | \
    jq -r '.data.result[] | ["http_requests", ("http_" + (.metric.method // "unknown") + "_" + (.metric.endpoint // "unknown")), .value[1], "count", (.metric.pod // "euicc"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Success/Failure Rates
    query_prometheus 'rate(rsp_provisioning_total{job="euicc"}[5m])' | \
    jq -r '.data.result[] | ["provisioning_rate", ("provisioning_" + (.metric.status // "unknown")), .value[1], "per_sec", (.metric.pod // "euicc"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Throughput
    query_prometheus 'rate(rsp_provisioning_total{job="euicc",status="success"}[5m])' | \
    jq -r '.data.result[] | ["throughput", "successful_provisioning", .value[1], "per_sec", (.metric.pod // "euicc"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Errors
    query_prometheus 'rate(rsp_provisioning_total{job="euicc",status!="success"}[5m])' | \
    jq -r '.data.result[] | ["errors", ("error_" + (.metric.status // "unknown")), .value[1], "per_sec", (.metric.pod // "euicc"), .value[0]] | @csv' 2>/dev/null | sed 's/"//g' || true
    
    # Resource Limits
    EUICC_CPU=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.cpu}' 2>/dev/null || echo "N/A")
    EUICC_MEM=$($KUBECTL get statefulset euicc -n m2m-rsp-sim -o jsonpath='{.spec.template.spec.containers[0].resources.limits.memory}' 2>/dev/null || echo "N/A")
    echo "resource_limits,cpu_limit,$EUICC_CPU,cpu,euicc,$(date +%s)"
    echo "resource_limits,memory_limit,$EUICC_MEM,memory,euicc,$(date +%s)"
    
    # Pod count
    EUICC_COUNT=$($KUBECTL get pods -n m2m-rsp-sim -l app=euicc --no-headers 2>/dev/null | wc -l | tr -d ' ')
    echo "resource_info,pod_count,$EUICC_COUNT,pods,euicc,$(date +%s)"
    
} > "$EUICC_FILE"

echo "  ✓ eUICC metrics saved to $(basename $EUICC_FILE)"

# ============================================================================
# SUMMARY REPORT
# ============================================================================
echo ""
echo "Creating summary report..."

SUMMARY_FILE="$OUTPUT_DIR/${BASE_FILENAME}_summary.txt"

{
    echo "M2M RSP Metrics Collection Summary"
    echo "=================================="
    echo ""
    echo "Collection Time: $(date)"
    echo "Unique ID: $UNIQUE_ID"
    echo "Hardware Profile: $HARDWARE_PROFILE"
    echo "PFS Status: $PFS_STATUS"
    echo "Network Profile: $NETWORK_PROFILE"
    echo "CPU Limit (eUICC): $CPU_LIMIT"
    echo "Memory Limit (eUICC): $MEM_LIMIT"
    echo ""
    echo "Collected Metrics Files:"
    echo "------------------------"
    echo "1. ${BASE_FILENAME}_smdp.csv - SM-DP+ metrics"
    echo "2. ${BASE_FILENAME}_smsr.csv - SM-SR metrics"
    echo "3. ${BASE_FILENAME}_euicc.csv - eUICC fleet metrics"
    echo ""
    echo "Data Location: $OUTPUT_DIR"
    echo ""
    echo "Metrics Included:"
    echo "  • CPU Usage (rate)"
    echo "  • Memory Usage (bytes and MB)"
    echo "  • Latency (ES3, ES5, ES8, Activate) - P50, P95, P99"
    echo "  • HTTP Requests (by endpoint)"
    echo "  • Success/Failure Rates"
    echo "  • Throughput (provisioning per second)"
    echo "  • Error Rates (by type)"
    echo "  • Resource Limits"
    echo ""
} > "$SUMMARY_FILE"

echo ""
echo "=========================================="
echo "Metrics collection complete!"
echo "=========================================="
echo ""
echo "Summary:"
echo "  Hardware Profile: $HARDWARE_PROFILE"
echo "  PFS Status:       $PFS_STATUS"
echo "  Network Profile:  $NETWORK_PROFILE"
echo "  Unique ID:        $UNIQUE_ID"
echo "  Base Filename:    $BASE_FILENAME"
echo ""
echo "Generated Files:"
ls -lh "$OUTPUT_DIR/${BASE_FILENAME}"* | awk '{print "  " $9 " (" $5 ")"}'
echo ""
echo "View Summary:"
echo "  cat $SUMMARY_FILE"
echo ""
echo "Analyze Metrics:"
echo "  # View SM-DP metrics"
echo "  column -t -s, $SMDP_FILE | less"
echo ""
echo "  # View SM-SR metrics"
echo "  column -t -s, $SMSR_FILE | less"
echo ""
echo "  # View eUICC metrics"
echo "  column -t -s, $EUICC_FILE | less"
echo ""
echo "  # Filter by metric type"
echo "  grep 'latency' $EUICC_FILE | column -t -s,"
echo "  grep 'cpu_usage' $EUICC_FILE | column -t -s,"
echo ""
