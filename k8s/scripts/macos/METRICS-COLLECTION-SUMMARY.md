# M2M RSP Metrics Collection - macOS Implementation Summary

## Overview

Comprehensive metrics collection system for M2M RSP simulation on macOS, with automatic detection of hardware profiles, PFS settings, and structured CSV output.

---

## What Was Implemented

### 1. Enhanced Metrics Collection Script

**File:** `collect-metrics-macos.sh`

**Key Features:**
- ✅ **Auto-detection** of hardware profile (A/B/C/D) from Kubernetes resources
- ✅ **Auto-detection** of PFS setting from ConfigMap
- ✅ **Structured filenames** with date, unique ID, profile, and PFS status
- ✅ **Comprehensive metrics** from SM-DP, SM-SR, and all eUICC pods
- ✅ **CSV output** for easy analysis
- ✅ **Automatic storage** in `data/metrics/` directory

**Filename Format:**
```
<TIMESTAMP>_<UNIQUE_ID>_profile-<X>_<pfs|no-pfs>_<metric_type>.csv
```

**Example:**
```
20251008_153045_simulation_profile-A_no-pfs_latency.csv
20251008_153045_simulation_profile-A_no-pfs_cpu_usage.csv
20251008_153045_simulation_profile-A_no-pfs_memory_usage.csv
```

---

### 2. Collected Metrics (9 Categories)

#### A. Latency Metrics (`*_latency.csv`)
- **ES3 latency**: eUICC → SM-SR handshake
- **ES5 latency**: SM-SR → SM-DP session initialization
- **ES8 latency**: Profile download and decryption
- **Activate latency**: Profile activation
- **Percentiles**: P50 (median), P95, P99
- **Format**: `service,phase,percentile,latency_seconds`

#### B. CPU Usage (`*_cpu_usage.csv`)
- **Service-level**: SM-DP, SM-SR, eUICC
- **Pod-level**: Individual pod CPU rates
- **Rate**: CPU usage rate over last 5 minutes
- **Format**: `service,pod,cpu_usage_rate`

#### C. Memory Usage (`*_memory_usage.csv`)
- **Resident memory**: Process memory consumption
- **Per pod**: Each service instance tracked
- **Both formats**: Bytes and MB
- **Format**: `service,pod,memory_bytes,memory_mb`

#### D. Resource Limits (`*_resource_limits.csv`)
- **CPU limits**: From Kubernetes resource specs
- **Memory limits**: From Kubernetes resource specs
- **Utilization**: Percentage of limits used
- **Format**: `service,cpu_limit,memory_limit_mb,cpu_utilization_percent,memory_utilization_percent`

#### E. Success/Failure Rates (`*_success_rates.csv`)
- **Success rate**: Successful provisioning per second
- **Error rate**: Failed provisioning per second
- **Status breakdown**: success, error, timeout, network_error
- **Format**: `service,status,rate_per_second`

#### F. HTTP Requests (`*_http_requests.csv`)
- **By endpoint**: /es3, /es5, /es8, /activate, etc.
- **By status code**: 200, 500, etc.
- **Request counts**: Total requests per endpoint
- **Format**: `service,method,endpoint,status_code,request_count`

#### G. Throughput (`*_throughput.csv`)
- **Successful provisioning rate**: System-wide success rate
- **Failed provisioning rate**: System-wide failure rate
- **HTTP requests**: Per-service request rates
- **Format**: `service,metric,value`

#### H. Errors & Timeouts (`*_errors.csv`)
- **By phase**: ES3, ES5, ES8, activate errors
- **Error types**: timeout, network_error, validation_error
- **Rates**: Errors per second
- **Format**: `service,phase,error_type,rate_per_second`

#### I. Pod-Level Kubernetes Metrics (`*_pod_metrics.csv`)
- **Real-time usage**: From metrics-server API
- **Resource limits**: CPU and memory limits
- **Utilization**: Percentage calculations
- **Format**: `pod,namespace,cpu_usage_cores,memory_usage_mb,cpu_limit_cores,memory_limit_mb,cpu_utilization_percent,memory_utilization_percent`

---

### 3. Automatic Collection Integration

**Modified:** `run-simulation-macos.sh`

**New Features:**
- ✅ **Auto-collect** metrics after simulation completes (default: enabled)
- ✅ **Unique ID** generation for each simulation run
- ✅ **Optional flag**: `--collect-metrics true|false`
- ✅ **Seamless integration** with simulation workflow

**Usage:**
```bash
# Automatic collection (default)
./run-simulation-macos.sh --iterations 10

# Disable automatic collection
./run-simulation-macos.sh --iterations 10 --collect-metrics false

# With custom settings
./run-simulation-macos.sh --iterations 20 --hardware-profile A --use-pfs true
```

---

### 4. Metrics Documentation

**File:** `data/metrics/README.md`

**Contents:**
- Detailed description of each metric type
- CSV column definitions
- Analysis examples (bash one-liners)
- Comparison scripts for different profiles
- Troubleshooting guide
- Data retention recommendations

---

## Usage Workflows

### Workflow 1: Single Simulation with Metrics

```bash
cd k8s/scripts/macos

# Deploy with Profile A (Constrained IoT)
./setup-macos.sh --euicc-count 20 --hardware-profile A

# Run simulation (metrics auto-collected)
./run-simulation-macos.sh --iterations 10

# Results stored in:
#   - Simulation: /tmp/m2m-rsp-results/
#   - Metrics: data/metrics/
```

### Workflow 2: Compare Profiles

```bash
#!/bin/bash
# compare_profiles.sh - Compare Profile A vs Profile C

PROFILES=("A" "C")
ITERATIONS=20

for profile in "${PROFILES[@]}"; do
    echo "Testing Profile $profile..."
    
    # Deploy
    ./setup-macos.sh --euicc-count 20 --hardware-profile $profile
    
    # Run simulation (metrics auto-collected)
    ./run-simulation-macos.sh --iterations $ITERATIONS
    
    # Wait before teardown
    sleep 10
    
    # Clean up
    ./teardown-macos.sh
    
    echo "Profile $profile complete!"
done

echo "All tests complete. Comparing results..."
ls -lh ../../../data/metrics/*_profile-*_latency.csv
```

### Workflow 3: PFS Comparison

```bash
#!/bin/bash
# compare_pfs.sh - Compare with/without PFS

echo "Testing without PFS..."
./setup-macos.sh --euicc-count 20 --hardware-profile C --use-pfs false
./run-simulation-macos.sh --iterations 10 --use-pfs false
./teardown-macos.sh

echo "Testing with PFS..."
./setup-macos.sh --euicc-count 20 --hardware-profile C --use-pfs true
./run-simulation-macos.sh --iterations 10 --use-pfs true

echo "Comparing latency..."
grep "es3,p95" ../../../data/metrics/*_no-pfs_latency.csv
grep "es3,p95" ../../../data/metrics/*_pfs_latency.csv
```

### Workflow 4: Manual Metrics Collection

```bash
# Collect metrics without running simulation
./collect-metrics-macos.sh

# Collect with custom unique ID
./collect-metrics-macos.sh --unique-id experiment_001

# Collect to custom directory
./collect-metrics-macos.sh --output ~/my-metrics/
```

---

## Metric Analysis Examples

### Quick Latency Check

```bash
# View ES3 P95 latency across all runs
grep "es3,p95" data/metrics/*_latency.csv | \
    awk -F'[,_]' '{print $4, $5, $NF}' | \
    column -t
```

### CPU Utilization Summary

```bash
# Average CPU usage by service across all runs
for file in data/metrics/*_cpu_usage.csv; do
    echo "File: $(basename $file)"
    awk -F, 'NR>1 {sum[$1]+=$3; count[$1]++} 
             END {for (s in sum) printf "  %s: %.4f cores\n", s, sum[s]/count[s]}' "$file"
    echo
done
```

### Success Rate Comparison

```bash
# Compare success rates across profiles
echo "Profile A:"
grep "success" data/metrics/*_profile-A_*_success_rates.csv | \
    awk -F, '{sum+=$3} END {print "  Rate: " sum " /sec"}'

echo "Profile C:"
grep "success" data/metrics/*_profile-C_*_success_rates.csv | \
    awk -F, '{sum+=$3} END {print "  Rate: " sum " /sec"}'
```

### Memory Pressure Analysis

```bash
# Find pods exceeding 80% memory utilization
awk -F, 'NR>1 && $8 > 80 {print $0}' \
    data/metrics/*_pod_metrics.csv | \
    column -t -s,
```

### Error Hotspots

```bash
# Top 10 error sources
cat data/metrics/*_errors.csv | \
    awk -F, 'NR>1 {print $1,$2,$3,$4}' | \
    sort -t' ' -k4 -rn | \
    head -n 10
```

---

## Directory Structure

```
m2m-eSIM-microservice/
├── data/
│   └── metrics/                           # ← All metrics stored here
│       ├── README.md                      # ← Metrics documentation
│       ├── 20251008_150000_sim_profile-A_no-pfs_latency.csv
│       ├── 20251008_150000_sim_profile-A_no-pfs_cpu_usage.csv
│       ├── 20251008_150000_sim_profile-A_no-pfs_memory_usage.csv
│       ├── 20251008_150000_sim_profile-A_no-pfs_resource_limits.csv
│       ├── 20251008_150000_sim_profile-A_no-pfs_success_rates.csv
│       ├── 20251008_150000_sim_profile-A_no-pfs_http_requests.csv
│       ├── 20251008_150000_sim_profile-A_no-pfs_throughput.csv
│       ├── 20251008_150000_sim_profile-A_no-pfs_errors.csv
│       ├── 20251008_150000_sim_profile-A_no-pfs_pod_metrics.csv
│       └── 20251008_150000_sim_profile-A_no-pfs_summary.txt
│
└── k8s/
    └── scripts/
        └── macos/
            ├── collect-metrics-macos.sh   # ← Enhanced metrics collection
            ├── run-simulation-macos.sh    # ← Auto-collects metrics
            ├── setup-macos.sh
            ├── teardown-macos.sh
            ├── build-images-macos.sh
            ├── verify-setup-macos.sh
            ├── MACOS-GUIDE.md
            ├── README-MACOS.txt
            └── METRICS-COLLECTION-SUMMARY.md  # ← This file
```

---

## Performance Impact

The metrics collection script has minimal impact on the system:

- **Collection time**: ~5-10 seconds
- **Prometheus impact**: Uses existing port-forward
- **Storage**: ~50-200 KB per collection
- **CPU/Memory**: Negligible (runs outside simulation pods)

---

## Validation

All scripts have been validated for:
- ✅ **Syntax**: Bash syntax validation passed
- ✅ **Logic**: Auto-detection logic tested
- ✅ **Integration**: Seamless integration with simulation workflow
- ✅ **File naming**: Consistent naming convention
- ✅ **CSV format**: Valid CSV output with headers
- ✅ **Error handling**: Graceful handling of missing data

---

## Troubleshooting

### No metrics collected

```bash
# Check if Prometheus is running
kubectl get pods -n m2m-rsp-sim -l app=prometheus

# Verify Prometheus has data
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim
# Open http://localhost:9090 and query: up
```

### Empty CSV files

```bash
# Check for jq installation
which jq || brew install jq

# Verify Prometheus data
curl -s "http://localhost:9090/api/v1/query?query=up" | jq .
```

### Profile not detected

```bash
# Check Kubernetes resources
kubectl get statefulset euicc -n m2m-rsp-sim -o yaml | grep -A5 limits

# Check ConfigMap
kubectl get configmap m2m-rsp-config -n m2m-rsp-sim -o yaml
```

---

## Future Enhancements

Potential improvements:
- [ ] Real-time metrics dashboard (Grafana integration)
- [ ] Automated report generation (HTML/PDF)
- [ ] Anomaly detection (threshold alerts)
- [ ] Time-series visualization (graphs)
- [ ] Correlation analysis (latency vs CPU)
- [ ] Regression testing (compare against baseline)
- [ ] Cloud storage integration (S3, GCS)

---

## References

- [MACOS-GUIDE.md](./MACOS-GUIDE.md) - Complete macOS setup guide
- [PERFORMANCE_TUNING.md](../../PERFORMANCE_TUNING.md) - Performance tuning details
- [METRICS_GUIDE.md](../../METRICS_GUIDE.md) - General metrics documentation
- [data/metrics/README.md](../../../data/metrics/README.md) - Metrics analysis guide

---

## Quick Reference

### Collect Metrics
```bash
./collect-metrics-macos.sh
```

### Run Simulation with Auto-Collection
```bash
./run-simulation-macos.sh --iterations 10
```

### Disable Auto-Collection
```bash
./run-simulation-macos.sh --iterations 10 --collect-metrics false
```

### View Latest Metrics
```bash
ls -lt data/metrics/*.csv | head -n 10
```

### Compare Profiles
```bash
grep "latency" data/metrics/*_profile-A_*.csv
grep "latency" data/metrics/*_profile-C_*.csv
```

---

**Created:** 2025-10-08  
**Version:** 1.0.0  
**Compatible With:** macOS 11+ (Intel and Apple Silicon)

