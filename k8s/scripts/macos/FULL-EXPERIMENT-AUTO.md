## M2M RSP Automated Experiment System

Comprehensive automation for comparing M2M RSP performance across hardware and network profiles.

---

## Overview

This system automates the complete experimental workflow:
1. Deploy 12 test configurations (4 hardware profiles × 3 network conditions)
2. Collect comprehensive metrics (latency, CPU, memory, errors)
3. Generate comparative visualizations
4. Produce statistical summary

---

## Quick Start

### 1. One-Time Setup

```bash
cd k8s/scripts/macos

# Install Python dependencies
./setup-experiment.sh
```

### 2. Run Full Experiment

```bash
# Run all 12 tests (2.5-3 hours)
./run-full-experiment.sh

# Or customize
./run-full-experiment.sh --euicc-count 20 --iterations 10
```

### 3. Analyze Results

```bash
# Activate Python environment
source venv/bin/activate

# Run analysis (use experiment ID from output)
python analyze-experiment.py --experiment-id 20251008_153045

# View graphs
open ../../../experiments/20251008_153045/graphs/
```

---

## Experiment Configuration

### Hardware Profiles

| Profile | SM-DP | SM-SR | eUICC | Use Case |
|---------|-------|-------|-------|----------|
| A | 100m CPU, 128Mi | 100m CPU, 128Mi | 50m CPU, 64Mi | Constrained IoT |
| B | 1 CPU, 1Gi | 500m CPU, 512Mi | 500m CPU, 512Mi | Embedded Gateway |
| C | 2 CPU, 4Gi | 2 CPU, 2Gi | 1 CPU, 1Gi | Edge Server |
| D | 4 CPU, 8Gi | 4 CPU, 4Gi | 2 CPU, 2Gi | Cloud |

### Network Profiles

| Profile | Latency | Jitter | Packet Loss | Bandwidth |
|---------|---------|--------|-------------|-----------|
| none | 0ms | - | 0% | Unlimited |
| lte | 100ms | ±20ms | 0.5% | 1 Mbit/s |
| nb-iot | 250ms | ±50ms | 1% | 50 Kbit/s |

**Implementation:** Application-level delays in Python services (macOS-compatible)

### Test Matrix (12 Total Tests)

```
Profile A × none, nb-iot, lte
Profile B × none, nb-iot, lte  
Profile C × none, nb-iot, lte
Profile D × none, nb-iot, lte
```

### Default Parameters

- **eUICC Count:** 20 pods
- **Iterations:** 10 provisioning cycles per test
- **PFS:** Disabled (realistic baseline without Perfect Forward Secrecy)
- **Workers:** 1 per service (fair comparison)

---

## Generated Outputs

### Graphs (5 PNG files)

1. **latency_network_comparison.png**
   - ES3 and ES8 latency comparison
   - NB-IoT vs LTE grouped by hardware profile
   - Shows network impact on handshake and download phases

2. **latency_waterfall_breakdown.png**
   - Stacked bar chart of all 12 test configurations
   - Per-phase breakdown: ES3, ES5, ES8, Activate
   - Highlights bottlenecks (>0.5s phases)

3. **cpu_seconds_per_success.png**
   - CPU consumption per successful provisioning
   - Lines for SM-DP, SM-SR, eUICC
   - Grouped by network profile (Ideal/NB-IoT/LTE)

4. **error_rates_by_profile.png**
   - Stacked bar chart of error types
   - Categories: Timeout, Error, Network Error
   - Percentage labels on bars

5. **resource_waste_heatmap.png**
   - Heat map: Profiles (rows) × Networks (columns)
   - Shows CPU consumed by failed operations
   - Color scale: Green (low waste) to Red (high waste)

### Data Files

- **experiment_summary.csv** - Statistical summary with all key metrics
- **experiment_config.json** - Test configuration parameters
- **experiment_log.txt** - Complete execution log
- **metrics/** - Raw CSV files from all tests

---

## Network Emulation (macOS Implementation)

Since `tc netem` (Linux traffic control) doesn't work on macOS, network delays are implemented at the application level:

**Implementation in `app/utils.py`:**

```python
async def simulate_network_delay():
    """Simulate network latency based on NETWORK_PROFILE."""
    profile = os.environ.get("NETWORK_PROFILE", "none")
    
    if profile == "lte":
        delay = 0.100 ± 0.020  # 100ms ± 20ms
    elif profile == "nb-iot":
        delay = 0.250 ± 0.050  # 250ms ± 50ms
    else:
        delay = 0.0
    
    await asyncio.sleep(delay)
```

**Applied in:**
- `app/sm_dp/main.py` - Before all HTTP responses
- `app/sm_sr/main.py` - Before all HTTP responses
- `app/euicc/main.py` - Before all HTTP responses

**Benefits:**
- ✅ Works on macOS, Linux, Windows
- ✅ Consistent across all Kubernetes environments
- ✅ Simulates realistic round-trip delays
- ✅ Includes jitter for real-world variation
- ✅ Preserves cryptographic processing measurements

---

## Metrics Collected

### Per Entity (SM-DP, SM-SR, eUICC)

**Latency:**
- ES3, ES5, ES8, Activate (P50, P95, P99)

**Resource Usage:**
- CPU usage rate (cores)
- Memory consumption (MB)
- Resource limits

**Performance:**
- Throughput (provisioning/sec)
- Success/failure rates
- HTTP request counts

**Errors:**
- Timeout rates
- Network errors
- Application errors

---

## Analysis Examples

### Compare Profile A vs Profile C

```bash
# Extract latency data
grep "^A," experiments/*/experiment_summary.csv
grep "^C," experiments/*/experiment_summary.csv

# Compare ES3 latency
awk -F, '$1=="A" && $2=="nb-iot" {print "Profile A NB-IoT:", $4}' \
    experiments/*/experiment_summary.csv
awk -F, '$1=="C" && $2=="nb-iot" {print "Profile C NB-IoT:", $4}' \
    experiments/*/experiment_summary.csv
```

### Find Bottlenecks

```bash
# Find tests with total latency > 1 second
awk -F, 'NR>1 && $8 > 1.0 {print $1, $2, $8}' \
    experiments/*/experiment_summary.csv | column -t
```

### CPU Efficiency

```bash
# Compare CPU usage across profiles
for p in A B C D; do
    echo "Profile $p:"
    awk -F, -v p="$p" '$1==p {sum+=$9+$10+$11; count++} 
                       END {print "  Avg total CPU:", sum/count}' \
        experiments/*/experiment_summary.csv
done
```

---

## Troubleshooting

### Experiment Failed Mid-Run

**Resume from specific test:**

```bash
# Edit run-full-experiment.sh and modify the loops:
for profile in C D; do  # Start from Profile C instead of A
    for network in "${NETWORKS[@]}"; do
        # ... rest of script
```

### Missing Metrics for Some Tests

**Check logs:**

```bash
cat experiments/<ID>/experiment_log.txt | grep ERROR
```

**Re-run specific test:**

```bash
./setup-macos.sh --hardware-profile A --network-profile nb-iot
./run-simulation-macos.sh --iterations 10
# Metrics will be collected automatically
```

### Analysis Script Errors

**Verify Python environment:**

```bash
source venv/bin/activate
pip list | grep -E "pandas|matplotlib|seaborn|numpy"
```

**Check data files:**

```bash
ls -lh experiments/<ID>/metrics/*.csv
```

---

## Advanced Usage

### Custom Experiment Runs

```bash
# Test only specific profiles
PROFILES=(A D)  # Modify in run-full-experiment.sh
NETWORKS=(nb-iot)

# Different fleet sizes
./run-full-experiment.sh --euicc-count 50 --iterations 20
```

### Combine Multiple Experiments

```bash
# Run experiments at different times
./run-full-experiment.sh  # Day 1
./run-full-experiment.sh  # Day 2 (different conditions)

# Compare in analysis
python analyze-experiment.py --experiment-id <ID1>
python analyze-experiment.py --experiment-id <ID2>

# Manually compare summary CSVs
diff experiments/<ID1>/experiment_summary.csv \
     experiments/<ID2>/experiment_summary.csv
```

### Export for Publications

All graphs are generated at 300 DPI and publication-ready:

```bash
# Convert to PDF
for png in experiments/<ID>/graphs/*.png; do
    sips -s format pdf "$png" --out "${png%.png}.pdf"
done
```

---

## Time Estimates

Based on 20 eUICCs and 10 iterations:

| Test Configuration | Estimated Time |
|-------------------|----------------|
| Single test (deploy + run + teardown) | 10-15 minutes |
| 12 tests × 12 minutes | ~2.5 hours |
| Analysis & graphing | ~2 minutes |
| **Total** | **~3 hours** |

**Breakdown per test:**
- Build & deploy: 2-3 min
- Pod stabilization: 30 sec
- Simulation (10 iterations): 3-6 min
- Metrics collection: 30 sec
- Teardown: 1-2 min
- Cool-down: 20 sec

---

## References

- [MACOS-GUIDE.md](./MACOS-GUIDE.md) - macOS setup guide
- [PERFORMANCE_TUNING.md](../../PERFORMANCE_TUNING.md) - Performance tuning details
- [METRICS-COLLECTION-SUMMARY.md](./METRICS-COLLECTION-SUMMARY.md) - Metrics implementation

---

**Last Updated:** 2025-10-08  
**Version:** 1.0.0


