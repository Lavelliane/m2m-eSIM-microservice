# M2M RSP Metrics Collection

This directory contains comprehensive metrics collected from M2M RSP simulation runs, organized by entity.

## File Naming Convention

Metrics are consolidated into **3 CSV files per collection run**, one for each entity:

```
<TIMESTAMP>_<UNIQUE_ID>_profile-<X>_<pfs|no-pfs>_network-<profile>_<entity>.csv
```

**Example:**
```
20251008_153045_sim_profile-A_no-pfs_network-none_smdp.csv
20251008_153045_sim_profile-A_no-pfs_network-none_smsr.csv
20251008_153045_sim_profile-A_no-pfs_network-none_euicc.csv
20251008_153045_sim_profile-A_no-pfs_network-none_summary.txt
```

**Filename Components:**
- `TIMESTAMP`: Date and time when metrics were collected (YYYYMMDD_HHMMSS)
- `UNIQUE_ID`: Unique identifier for this collection run
- `profile-X`: Hardware profile (A=Constrained IoT, B=Gateway, C=Edge, D=Cloud)
- `pfs|no-pfs`: Whether Perfect Forward Secrecy was enabled
- `network-X`: Network profile (none, nb-iot, lte)
- `entity`: Service entity (smdp, smsr, euicc)

## File Structure

### CSV Format

All metrics files use a consistent format:

```csv
metric_type,metric_name,value,unit,pod,timestamp
cpu_usage,cpu_rate,0.0234,cores,sm-dp-7b8f9c6d-xyz,1696789234
memory_usage,resident_memory_mb,64,MB,sm-dp-7b8f9c6d-xyz,1696789234
latency_es3,latency_es3_p95,0.125,seconds,sm-sr,1696789234
```

**Columns:**
- `metric_type`: Category of metric (cpu_usage, memory_usage, latency_*, http_requests, provisioning_rate, throughput, errors, resource_limits)
- `metric_name`: Specific metric name
- `value`: Metric value
- `unit`: Unit of measurement (cores, bytes, MB, seconds, count, per_sec, etc.)
- `pod`: Pod name or service identifier
- `timestamp`: Unix timestamp when metric was collected

## Collected Metrics by Entity

### 1. SM-DP Metrics (`*_smdp.csv`)

**Metrics included:**
- **CPU Usage**: Process CPU rate over 5-minute window
- **Memory Usage**: Resident memory in bytes and MB
- **ES5 Latency**: SM-SR → SM-DP session initialization (P50, P95, P99)
- **HTTP Requests**: Request counts by endpoint and method
- **Provisioning Rates**: Success and failure rates
- **Throughput**: Successful provisioning per second
- **Errors**: Error rates by type
- **Resource Limits**: CPU and memory limits from Kubernetes

**Example metrics:**
```csv
metric_type,metric_name,value,unit,pod,timestamp
cpu_usage,cpu_rate,0.0234,cores,sm-dp-597888c997-bmp2r,1696789234
memory_usage,resident_memory_mb,53,MB,sm-dp-597888c997-bmp2r,1696789234
latency_es5,latency_es5_p95,0.089,seconds,sm-dp,1696789234
```

---

### 2. SM-SR Metrics (`*_smsr.csv`)

**Metrics included:**
- **CPU Usage**: Process CPU rate over 5-minute window
- **Memory Usage**: Resident memory in bytes and MB
- **ES3 Latency**: eUICC → SM-SR handshake (P50, P95, P99)
- **ES8 Latency**: eUICC → SM-SR → SM-DP profile download (P50, P95, P99)
- **Activate Latency**: Profile activation (P50, P95, P99)
- **HTTP Requests**: Request counts by endpoint and method
- **Provisioning Rates**: Success and failure rates
- **Throughput**: Successful provisioning per second
- **Errors**: Error rates by type
- **Resource Limits**: CPU and memory limits from Kubernetes

**Example metrics:**
```csv
metric_type,metric_name,value,unit,pod,timestamp
cpu_usage,cpu_rate,0.0189,cores,sm-sr-54dbdbfc6b-td2kr,1696789234
memory_usage,resident_memory_mb,76,MB,sm-sr-54dbdbfc6b-td2kr,1696789234
latency_es3,latency_es3_p95,0.125,seconds,sm-sr,1696789234
latency_es8,latency_es8_p95,0.245,seconds,sm-sr,1696789234
```

---

### 3. eUICC Metrics (`*_euicc.csv`)

**Metrics included:**
- **CPU Usage**: Process CPU rate for each eUICC pod
- **Memory Usage**: Resident memory for each eUICC pod
- **ES3 Latency**: Client-side ES3 latency (P50, P95, P99)
- **ES8 Latency**: Client-side ES8 latency (P50, P95, P99)
- **Activate Latency**: Client-side activation latency (P50, P95, P99)
- **HTTP Requests**: Request counts by endpoint and method
- **Provisioning Rates**: Success and failure rates per pod
- **Throughput**: Successful provisioning per second
- **Errors**: Error rates by type
- **Resource Limits**: CPU and memory limits from Kubernetes
- **Pod Count**: Total number of eUICC pods

**Example metrics:**
```csv
metric_type,metric_name,value,unit,pod,timestamp
cpu_usage,cpu_rate,0.0456,cores,euicc-0,1696789234
memory_usage,resident_memory_mb,64,MB,euicc-0,1696789234
latency_es3,latency_es3_p95,0.134,seconds,euicc-0,1696789234
resource_info,pod_count,20,pods,euicc,1696789234
```

---

## Analysis Examples

### View All Metrics for an Entity

```bash
# View SM-DP metrics
column -t -s, 20251008_*_smdp.csv | less

# View SM-SR metrics
column -t -s, 20251008_*_smsr.csv | less

# View eUICC metrics
column -t -s, 20251008_*_euicc.csv | less
```

### Filter by Metric Type

```bash
# View only latency metrics
grep 'latency' 20251008_*_smsr.csv | column -t -s,

# View only CPU usage
grep 'cpu_usage' 20251008_*_euicc.csv | column -t -s,

# View only memory usage
grep 'memory_usage' 20251008_*_smdp.csv | column -t -s,

# View errors
grep 'errors' 20251008_*_smsr.csv | column -t -s,
```

### Compare Latency Across Profiles

```bash
# ES3 P95 latency comparison
echo "Profile A:"
grep 'latency_es3_p95' *_profile-A_*_smsr.csv | awk -F, '{print $3}'

echo "Profile C:"
grep 'latency_es3_p95' *_profile-C_*_smsr.csv | awk -F, '{print $3}'
```

### Average CPU Usage per Entity

```bash
# SM-DP average CPU
awk -F, '$1=="cpu_usage" {sum+=$3; count++} END {print "SM-DP Avg CPU:", sum/count, "cores"}' \
    *_smdp.csv

# SM-SR average CPU
awk -F, '$1=="cpu_usage" {sum+=$3; count++} END {print "SM-SR Avg CPU:", sum/count, "cores"}' \
    *_smsr.csv

# eUICC average CPU (across all pods)
awk -F, '$1=="cpu_usage" {sum+=$3; count++} END {print "eUICC Avg CPU:", sum/count, "cores"}' \
    *_euicc.csv
```

### Memory Usage Analysis

```bash
# Total memory usage by entity
echo "SM-DP Memory:"
awk -F, '$2=="resident_memory_mb" {print $3, $4}' *_smdp.csv | head -n1

echo "SM-SR Memory:"
awk -F, '$2=="resident_memory_mb" {print $3, $4}' *_smsr.csv | head -n1

echo "eUICC Total Memory:"
awk -F, '$2=="resident_memory_mb" {sum+=$3; count++} END {print sum, "MB across", count, "pods"}' \
    *_euicc.csv
```

### Latency Statistics

```bash
# ES3 latency percentiles
echo "ES3 Latency (SM-SR):"
grep 'latency_es3' *_profile-A_*_smsr.csv | \
    awk -F, '{printf "  %s: %s %s\n", $2, $3, $4}' | sort

# ES8 latency percentiles
echo "ES8 Latency (SM-SR):"
grep 'latency_es8' *_profile-A_*_smsr.csv | \
    awk -F, '{printf "  %s: %s %s\n", $2, $3, $4}' | sort
```

### Success/Failure Rates

```bash
# Provisioning rates for each entity
echo "SM-DP Provisioning:"
grep 'provisioning_rate' *_smdp.csv | column -t -s,

echo "SM-SR Provisioning:"
grep 'provisioning_rate' *_smsr.csv | column -t -s,

echo "eUICC Provisioning:"
grep 'provisioning_rate' *_euicc.csv | column -t -s,
```

### Resource Utilization

```bash
# Resource limits and usage
echo "Resource Limits:"
grep 'resource_limits' *_profile-A_*.csv | column -t -s,

# Calculate utilization (requires metrics-server)
# This would need to be done during collection
```

## Comparing Hardware Profiles

### Create Comparison Script

```bash
#!/bin/bash
# compare_profiles.sh - Compare Profile A vs Profile C

echo "=== Profile A vs Profile C Comparison ==="
echo ""

echo "ES3 Latency (P95):"
echo "  Profile A:"
grep 'latency_es3_p95' *_profile-A_*_smsr.csv | awk -F, '{print "   ", $3, $4}'
echo "  Profile C:"
grep 'latency_es3_p95' *_profile-C_*_smsr.csv | awk -F, '{print "   ", $3, $4}'

echo ""
echo "CPU Usage (eUICC avg):"
echo "  Profile A:"
awk -F, '$1=="cpu_usage" {sum+=$3; count++} END {printf "    %.4f cores\n", sum/count}' \
    *_profile-A_*_euicc.csv
echo "  Profile C:"
awk -F, '$1=="cpu_usage" {sum+=$3; count++} END {printf "    %.4f cores\n", sum/count}' \
    *_profile-C_*_euicc.csv

echo ""
echo "Memory Usage (eUICC total):"
echo "  Profile A:"
awk -F, '$2=="resident_memory_mb" {sum+=$3} END {print "   ", sum, "MB"}' \
    *_profile-A_*_euicc.csv
echo "  Profile C:"
awk -F, '$2=="resident_memory_mb" {sum+=$3} END {print "   ", sum, "MB"}' \
    *_profile-C_*_euicc.csv
```

## Comparing PFS vs No-PFS

```bash
# Compare latency with/without PFS
echo "ES3 Latency Comparison:"
echo "Without PFS:"
grep 'latency_es3_p95' *_no-pfs_*_smsr.csv | awk -F, '{print "  ", $3, $4}'
echo "With PFS:"
grep 'latency_es3_p95' *_pfs_*_smsr.csv | awk -F, '{print "  ", $3, $4}'
```

## Network Profile Impact

```bash
# Compare latency across network profiles
for profile in none nb-iot lte; do
    echo "Network Profile: $profile"
    grep 'latency_es3_p95' *_network-${profile}_*_smsr.csv | \
        awk -F, '{printf "  ES3 P95: %s %s\n", $3, $4}'
    echo ""
done
```

## Automation

### Automatic Collection

Metrics are automatically collected after each simulation run:

```bash
# Metrics collected automatically
./run-simulation-macos.sh --iterations 10

# Disable automatic collection
./run-simulation-macos.sh --iterations 10 --collect-metrics false

# Manual collection
./collect-metrics-macos.sh
```

### Scheduled Collection

Use cron to collect metrics periodically:

```bash
# Collect metrics every hour
0 * * * * cd /path/to/k8s/scripts/macos && ./collect-metrics-macos.sh
```

## Data Retention

Recommended retention policy:
- **Short-term testing**: Keep last 7 days
- **Performance analysis**: Keep all unique profile combinations
- **Regression testing**: Keep baseline + recent runs

**Cleanup old metrics:**

```bash
# Remove metrics older than 7 days
find data/metrics -name "*.csv" -mtime +7 -delete
find data/metrics -name "*.txt" -mtime +7 -delete

# Keep only latest 10 runs per profile
for profile in A B C D; do
    ls -t data/metrics/*_profile-${profile}_*_summary.txt | tail -n +11 | \
    while read summary; do
        base=$(echo "$summary" | sed 's/_summary.txt//')
        rm -f ${base}*.csv ${base}*.txt
    done
done
```

## Troubleshooting

### No metrics collected

**Check Prometheus:**
```bash
kubectl get pods -n m2m-rsp-sim -l app=prometheus
kubectl logs -n m2m-rsp-sim -l app=prometheus
```

### Empty CSV files

**Possible causes:**
1. Prometheus hasn't scraped data yet (wait 10-15 seconds after simulation)
2. No activity in the simulation
3. Metric names changed

**Verify Prometheus has data:**
```bash
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim
# Open http://localhost:9090 and run query: up
```

### Missing data for specific metrics

**Check if metrics are being exposed:**
```bash
# Check SM-DP metrics endpoint
kubectl port-forward svc/sm-dp 8001:8001 -n m2m-rsp-sim
curl http://localhost:8001/metrics | grep rsp_
```

## CSV Schema Reference

### Metric Types

| metric_type | Description | Units |
|-------------|-------------|-------|
| cpu_usage | CPU usage rate | cores |
| memory_usage | Memory consumption | bytes, MB |
| latency_es3 | ES3 phase latency | seconds |
| latency_es5 | ES5 phase latency | seconds |
| latency_es8 | ES8 phase latency | seconds |
| latency_activate | Activation latency | seconds |
| http_requests | HTTP request counts | count |
| provisioning_rate | Provisioning rate | per_sec |
| throughput | Successful provisioning | per_sec |
| errors | Error rates | per_sec |
| resource_limits | Kubernetes limits | various |
| resource_info | Resource information | various |

### Latency Percentiles

- `p50`: Median (50th percentile)
- `p95`: 95th percentile
- `p99`: 99th percentile

## References

- [PERFORMANCE_TUNING.md](../../k8s/PERFORMANCE_TUNING.md) - Performance tuning guide
- [METRICS_GUIDE.md](../../k8s/METRICS_GUIDE.md) - Detailed metrics documentation
- [MACOS-GUIDE.md](../../k8s/scripts/macos/MACOS-GUIDE.md) - macOS setup guide
- [Prometheus Documentation](https://prometheus.io/docs/)

---

**Last Updated:** 2025-10-08  
**Version:** 2.0.0 (Consolidated format)
