# Metrics and Failure Tracking Guide

## Overview

The M2M RSP Fleet Orchestrator now includes comprehensive timeout handling and failure tracking to provide realistic metrics for IoT device provisioning at scale.

## Timeout Configuration

### Default Timeout
- **30 seconds** per provisioning attempt (ES3 → ES8 → Activate)
- Configurable via `--timeout` parameter

### Setting Custom Timeout

```bash
# Short timeout for fast networks (10 seconds)
./run-simulation.sh --iterations 10 --timeout 10

# Long timeout for constrained networks (60 seconds)
./run-simulation.sh --iterations 10 --timeout 60 --network-profile nb-iot

# Very constrained IoT devices
./run-simulation.sh --iterations 20 --timeout 120 --hardware-profile A
```

## Failure Types Tracked

The orchestrator tracks and reports three types of failures:

### 1. **Timeout**
- Provisioning attempt exceeds the configured timeout
- Common causes:
  - Network congestion
  - Slow eUICC processing (constrained hardware)
  - SM-DP/SM-SR overload

### 2. **Network Error**
- Connection failures, DNS issues, network unavailability
- Common causes:
  - Pod not ready
  - Service discovery issues
  - Network partition

### 3. **Error**
- Application-level errors (HTTP 4xx/5xx, protocol errors)
- Common causes:
  - Invalid credentials
  - Profile not available
  - Protocol violations

## Metrics Output

### Real-Time Logging

During each iteration, you'll see:
```
Iteration 1/10
Complete: 8/10 success, 2 failed (timeout: 1, error: 1) in 5.23s
```

### Final Statistics

```
STATISTICS:
Total: 100, Success: 95 (95.0%)
Failures: 5 (Timeout: 3, Network: 1, Error: 1)
Success Duration: avg=0.13s, min=0.12s, max=0.16s

Sample Failures (first 5):
  1. [euicc-3] timeout: Timeout after 30s
  2. [euicc-7] network_error: Network error: Cannot connect to host
  3. [euicc-9] error: ES3 failed with status 500
```

### CSV Export

Results are exported to `/tmp/m2m-rsp-results/fleet_summary_TIMESTAMP.csv` with resource metrics:

```csv
iteration,euicc_name,status,duration,es3_time,es8_time,activate_time,cpu_millicores_start,cpu_millicores_end,memory_mb_start,memory_mb_end,error
1,euicc-0,success,0.134,0.045,0.056,0.033,45.2,52.1,85.3,92.1,
1,euicc-1,success,0.142,0.048,0.058,0.036,48.1,54.3,87.2,93.5,
1,euicc-2,timeout,30.001,0.045,,,98.5,99.8,120.4,127.9,Timeout after 30s
1,euicc-3,success,0.138,0.046,0.057,0.035,46.7,53.2,86.1,91.8,
```

**Resource Metrics Columns:**
- `cpu_millicores_start` - CPU usage at start of provisioning (in millicores, 1000m = 1 CPU)
- `cpu_millicores_end` - CPU usage at end of provisioning
- `memory_mb_start` - Memory usage at start (in MB)
- `memory_mb_end` - Memory usage at end (in MB)

### JSON Export

Detailed results in `/tmp/m2m-rsp-results/fleet_results_TIMESTAMP.json` with resource metrics:

```json
[
  {
    "euicc_name": "euicc-0",
    "euicc_ip": "10.1.121.45",
    "euicc_ordinal": "0",
    "status": "success",
    "error": null,
    "session_id": "abc123",
    "start_time": 1696034567.123,
    "duration": 0.134,
    "iteration": 1,
    "cpu_millicores_start": 45.2,
    "cpu_millicores_end": 52.1,
    "memory_mb_start": 85.3,
    "memory_mb_end": 92.1,
    "phase_timings": {
      "es3": 0.045,
      "es8": 0.056,
      "activate": 0.033
    }
  },
  {
    "euicc_name": "euicc-2",
    "status": "timeout",
    "error": "Timeout after 30s",
    "duration": 30.001,
    "iteration": 1,
    "cpu_millicores_start": 98.5,
    "cpu_millicores_end": 99.8,
    "memory_mb_start": 120.4,
    "memory_mb_end": 127.9,
    "phase_timings": {
      "es3": 0.045
    }
  }
]
```

## Analyzing Resource Metrics

### Correlating Failures with Resource Usage

The CSV now includes CPU and memory metrics to help identify resource-related issues:

**Analyze CPU-constrained failures:**
```bash
# Find high CPU usage during timeouts
cat /tmp/m2m-rsp-results/*.csv | awk -F',' '$3=="timeout" && $8>90 {print $2, $8"m CPU"}'

# Average CPU increase during successful provisioning
cat /tmp/m2m-rsp-results/*.csv | awk -F',' '$3=="success" {sum+=($9-$8); count++} END {print "Avg CPU increase:", sum/count "m"}'
```

**Analyze memory-constrained failures:**
```bash
# Find high memory usage during timeouts
cat /tmp/m2m-rsp-results/*.csv | awk -F',' '$3=="timeout" && $10>110 {print $2, $10"MB"}'

# Memory growth during provisioning
cat /tmp/m2m-rsp-results/*.csv | awk -F',' '$3=="success" {sum+=($11-$10); count++} END {print "Avg memory increase:", sum/count "MB"}'
```

**Identify resource-constrained pods:**
```bash
# Pods consistently using >90% of limits (Profile A: 100m CPU, 128MB RAM)
cat /tmp/m2m-rsp-results/*.csv | awk -F',' '$9>90 || $11>115 {print $2, "CPU:"$9"m, MEM:"$11"MB"}' | sort | uniq -c
```

**JSON analysis with jq:**
```bash
# Correlation: timeout rate vs CPU usage
cat /tmp/m2m-rsp-results/*.json | jq -r '
  group_by(.status) | 
  map({
    status: .[0].status, 
    count: length, 
    avg_cpu_end: (map(.cpu_millicores_end // 0) | add / length),
    avg_mem_end: (map(.memory_mb_end // 0) | add / length)
  })'

# Find pods that hit resource limits during failures
cat /tmp/m2m-rsp-results/*.json | jq '.[] | select(.status!="success" and .cpu_millicores_end > 95) | {euicc_name, status, cpu: .cpu_millicores_end, memory: .memory_mb_end}'
```

### Understanding the Metrics

**CPU Usage (millicores):**
- **1000m = 1 CPU core**
- Profile A limit: 100m (0.1 CPU)
- Profile B limit: 500m (0.5 CPU)  
- Profile C limit: 1000m (1 CPU)
- Profile D limit: 2000m (2 CPUs)

**Memory Usage (MB):**
- Profile A limit: 128 MB
- Profile B limit: 512 MB
- Profile C limit: 1024 MB (1 GB)
- Profile D limit: 2048 MB (2 GB)

**Warning Signs:**
- **CPU >90% of limit**: Likely CPU throttling
- **Memory >90% of limit**: Risk of OOMKill
- **High resource + timeout**: Resource constraint causing slowdown
- **Low resource + timeout**: Network or service issue, not resources

## Use Cases

### 1. Testing Network Resilience

```bash
# Simulate NB-IoT with short timeout to induce failures
./setup.sh --network-profile nb-iot --euicc-count 50
./run-simulation.sh --iterations 20 --timeout 5

# Expected: Higher timeout rate due to network delays
```

### 2. Hardware Constraint Analysis

```bash
# Constrained IoT devices with realistic timeout
./setup.sh --hardware-profile A --euicc-count 100
./run-simulation.sh --iterations 10 --timeout 60

# Measure: How many devices timeout under resource constraints?
# Analyze: CPU and memory usage during failures
cat /tmp/m2m-rsp-results/*.csv | awk -F',' '
  $3=="timeout" {timeouts++; cpu_sum+=$9; mem_sum+=$11}
  END {print "Timeouts:", timeouts, "Avg CPU:", cpu_sum/timeouts"m", "Avg Mem:", mem_sum/timeouts"MB"}'
```

### 3. Load Testing

```bash
# High load with moderate timeout
./setup.sh --euicc-count 200 --hardware-profile C
./run-simulation.sh --iterations 5 --timeout 30

# Observe: SM-DP/SM-SR performance under load
```

### 4. Baseline Performance

```bash
# Ideal conditions
./setup.sh --euicc-count 10 --hardware-profile D
./run-simulation.sh --iterations 50 --timeout 10

# Expected: 100% success rate, low latency
```

## Analyzing Results

### Success Rate Analysis

```bash
# View summary
cat /tmp/m2m-rsp-results/*.csv | grep -c "success"
cat /tmp/m2m-rsp-results/*.csv | grep -c "timeout"
cat /tmp/m2m-rsp-results/*.csv | grep -c "error"
```

### Latency Distribution

```bash
# Extract successful durations
cat /tmp/m2m-rsp-results/*.csv | grep "success" | cut -d',' -f4 | sort -n
```

### Failure Patterns

```bash
# Group failures by eUICC
cat /tmp/m2m-rsp-results/*.csv | grep -v "success" | cut -d',' -f2 | sort | uniq -c
```

### Using jq for JSON Analysis

```bash
# Average success duration
cat /tmp/m2m-rsp-results/*.json | jq '[.[] | select(.status=="success") | .duration] | add/length'

# Timeout rate by iteration
cat /tmp/m2m-rsp-results/*.json | jq 'group_by(.iteration) | map({iteration: .[0].iteration, timeouts: map(select(.status=="timeout")) | length})'

# Phase-wise latency
cat /tmp/m2m-rsp-results/*.json | jq '[.[] | select(.status=="success")] | {es3: (map(.phase_timings.es3) | add/length), es8: (map(.phase_timings.es8) | add/length), activate: (map(.phase_timings.activate) | add/length)}'
```

## Prometheus Metrics

In addition to orchestrator metrics, Prometheus collects per-pod metrics:

```promql
# Success rate over time
rate(rsp_activate_total{status="success"}[5m]) / rate(rsp_activate_total[5m])

# P95 latency for ES3 handshake
histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[5m]))

# Timeout rate
rate(rsp_activate_total{status="timeout"}[5m])

# Error rate by type
sum by (error_type) (rate(rsp_errors_total[5m]))
```

## Best Practices

1. **Set Realistic Timeouts**
   - NB-IoT: 60-120s
   - LTE: 30-60s
   - No network shaping: 10-30s

2. **Monitor Failure Patterns**
   - Consistent timeouts → increase timeout or improve network
   - Random errors → check service logs
   - High network errors → check pod readiness

3. **Iterate Gradually**
   - Start with small fleet (10 eUICCs)
   - Increase gradually (50, 100, 200+)
   - Monitor resource usage

4. **Compare Configurations**
   - Run same test with different profiles
   - Export results with descriptive names
   - Use CSV for statistical analysis

## Example: Complete Analysis Workflow

```bash
# 1. Baseline test
./setup.sh --euicc-count 20 --hardware-profile C
./run-simulation.sh --iterations 10 --timeout 30
cp /tmp/m2m-rsp-results/*.csv ./results/baseline.csv

# 2. Constrained test
./teardown.sh
./setup.sh --euicc-count 20 --hardware-profile A
./run-simulation.sh --iterations 10 --timeout 60
cp /tmp/m2m-rsp-results/*.csv ./results/constrained.csv

# 3. Network stress test
./teardown.sh
./setup.sh --euicc-count 20 --hardware-profile C --network-profile nb-iot
./run-simulation.sh --iterations 10 --timeout 120
cp /tmp/m2m-rsp-results/*.csv ./results/nb-iot.csv

# 4. Compare results
echo "Baseline success rate:"
grep -c "success" ./results/baseline.csv
echo "Constrained success rate:"
grep -c "success" ./results/constrained.csv
echo "NB-IoT success rate:"
grep -c "success" ./results/nb-iot.csv
```

## Troubleshooting

### High Timeout Rate

**Symptoms**: >10% timeout rate

**Solutions**:
1. Increase timeout: `--timeout 60`
2. Reduce load: fewer eUICCs or iterations
3. Increase resources: higher hardware profile
4. Check network profile: disable or use LTE instead of NB-IoT

### High Error Rate

**Symptoms**: >5% error rate

**Solutions**:
1. Check pod logs: `kubectl logs -l app=sm-dp -n m2m-rsp-sim`
2. Verify services are ready: `kubectl get pods -n m2m-rsp-sim`
3. Check resource limits: pods may be OOMKilled

### All Failures

**Symptoms**: 0% success rate

**Solutions**:
1. Verify services are running: `./verify-setup.sh`
2. Check service connectivity: `kubectl exec -it euicc-0 -n m2m-rsp-sim -- curl http://sm-sr:8002/metrics`
3. Review orchestrator logs: `kubectl logs -l job-name=euicc-fleet-test -n m2m-rsp-sim`

---

**Remember**: Failures are part of realistic IoT simulations! Use them to understand system behavior under stress and improve resilience.
