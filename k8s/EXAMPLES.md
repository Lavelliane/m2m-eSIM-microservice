# Example Scenarios and Use Cases

This document provides concrete examples for common M2M RSP simulation scenarios.

## Table of Contents

1. [Performance Comparison: PSK vs DHE](#1-performance-comparison-psk-vs-dhe)
2. [Scalability Testing](#2-scalability-testing)
3. [Network Condition Analysis](#3-network-condition-analysis)
4. [Hardware Profile Comparison](#4-hardware-profile-comparison)
5. [Large-Scale Fleet Simulation](#5-large-scale-fleet-simulation)
6. [Latency Analysis](#6-latency-analysis)

---

## 1. Performance Comparison: PSK vs DHE

**Goal**: Compare cryptographic performance between Pre-Shared Key (PSK) and Diffie-Hellman Ephemeral (DHE) modes.

### Setup

```bash
cd k8s/scripts
./setup.sh --euicc-count 30 --hardware-profile C
```

### Run PSK Test

```bash
./run-simulation.sh --iterations 20 --use-pfs false
```

### Run DHE Test

```bash
# Update ConfigMap to enable PFS
kubectl patch configmap m2m-rsp-config -n m2m-rsp-sim \
  --type merge \
  -p '{"data":{"RSP_USE_PFS_DEFAULT":"true"}}'

# Restart pods to pick up changes
kubectl rollout restart deployment/sm-dp -n m2m-rsp-sim
kubectl rollout restart deployment/sm-sr -n m2m-rsp-sim
kubectl rollout restart statefulset/euicc -n m2m-rsp-sim

# Wait for restart
sleep 30

# Run with DHE
./run-simulation.sh --iterations 20 --use-pfs true
```

### Analysis

```bash
# Compare results
kubectl cp m2m-rsp-sim/<orchestrator-pod>:/data/fleet_summary_*.csv ./results/

# Query Prometheus for ES3 latency comparison
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim &

# Visit http://localhost:9090 and run:
# histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[5m]))
```

**Expected Results**:
- PSK: ~50-100ms per ES3 handshake
- DHE: ~150-250ms per ES3 handshake (slower due to ECDH)
- DHE provides Perfect Forward Secrecy at ~2-3x latency cost

---

## 2. Scalability Testing

**Goal**: Determine maximum throughput of central SM-DP/SM-SR with increasing eUICC fleet size.

### Test Series

```bash
# Test with 10 eUICCs
./setup.sh --euicc-count 10
./run-simulation.sh --iterations 10
./collect-metrics.sh --output ./results/scale-10

# Scale to 50
kubectl scale statefulset euicc --replicas=50 -n m2m-rsp-sim
kubectl wait --for=condition=ready pod -l app=euicc -n m2m-rsp-sim --timeout=300s
./run-simulation.sh --iterations 10
./collect-metrics.sh --output ./results/scale-50

# Scale to 100
kubectl scale statefulset euicc --replicas=100 -n m2m-rsp-sim
kubectl wait --for=condition=ready pod -l app=euicc -n m2m-rsp-sim --timeout=300s
./run-simulation.sh --iterations 10
./collect-metrics.sh --output ./results/scale-100
```

### Metrics to Track

```promql
# Provisions per second
rate(rsp_activate_total{status="success"}[5m])

# SM-DP CPU usage
rate(process_cpu_seconds_total{job="sm-dp"}[5m])

# P99 latency at SM-DP
histogram_quantile(0.99, rate(rsp_es5_duration_seconds_bucket{job="sm-dp"}[5m]))
```

**Expected Results**:
- Linear scaling up to ~50 eUICCs on typical hardware
- Potential bottleneck at SM-DP with 100+ concurrent requests
- CPU becomes limiting factor before network

---

## 3. Network Condition Analysis

**Goal**: Understand impact of IoT network conditions on provisioning performance.

### Baseline (No Network Emulation)

```bash
./setup.sh --euicc-count 20 --network-profile none
./run-simulation.sh --iterations 15
```

### LTE Network

```bash
./teardown.sh
./setup.sh --euicc-count 20 --network-profile lte
./run-simulation.sh --iterations 15
```

### NB-IoT Network

```bash
./teardown.sh
./setup.sh --euicc-count 20 --network-profile nb-iot
./run-simulation.sh --iterations 15
```

### Analysis

| Profile | Latency | Bandwidth | Expected Duration |
|---------|---------|-----------|-------------------|
| None    | 0ms     | Unlimited | ~2-3s per device  |
| LTE     | 100ms   | 1 Mbit/s  | ~4-5s per device  |
| NB-IoT  | 250ms   | 50 Kbit/s | ~8-12s per device |

**Key Insights**:
- Network latency dominates total provisioning time
- NB-IoT constraints require careful protocol optimization
- Packet loss causes retransmissions and increased latency

---

## 4. Hardware Profile Comparison

**Goal**: Compare provisioning performance across different hardware tiers.

### Profile A: Constrained IoT

```bash
./setup.sh --euicc-count 30 --hardware-profile A
./run-simulation.sh --iterations 10
```

Resource limits:
- SM-DP: 0.2 CPU, 256M RAM
- eUICC: 0.1 CPU, 128M RAM

Expected: Slower crypto operations, possible CPU throttling

### Profile C: Edge Server (Baseline)

```bash
./teardown.sh
./setup.sh --euicc-count 30 --hardware-profile C
./run-simulation.sh --iterations 10
```

Resource limits:
- SM-DP: 2 CPU, 4G RAM
- eUICC: 1 CPU, 1G RAM

Expected: Good baseline performance

### Profile D: Cloud

```bash
./teardown.sh
./setup.sh --euicc-count 30 --hardware-profile D
./run-simulation.sh --iterations 10
```

Resource limits:
- SM-DP: 4 CPU, 8G RAM
- eUICC: 2 CPU, 2G RAM

Expected: Best performance, minimal CPU throttling

### Comparison Query

```promql
# CPU throttling
rate(container_cpu_cfs_throttled_seconds_total[5m])

# Memory pressure
container_memory_working_set_bytes / container_spec_memory_limit_bytes
```

---

## 5. Large-Scale Fleet Simulation

**Goal**: Simulate a realistic IoT deployment with hundreds of devices.

### Configuration

```bash
# Use constrained profile to fit more devices
./setup.sh --euicc-count 200 --hardware-profile A --network-profile lte

# Check cluster resources
kubectl top nodes
```

### Staged Provisioning

Instead of provisioning all at once, use multiple orchestrator runs:

```bash
# Run 1: First 100 devices
kubectl scale statefulset euicc --replicas=100 -n m2m-rsp-sim
./run-simulation.sh --iterations 5

# Run 2: Scale to 200
kubectl scale statefulset euicc --replicas=200 -n m2m-rsp-sim
kubectl wait --for=condition=ready pod -l app=euicc -n m2m-rsp-sim --timeout=600s
./run-simulation.sh --iterations 5
```

### Metrics Collection

```bash
# Collect comprehensive metrics
./collect-metrics.sh --output ./results/large-scale

# Copy orchestrator results
POD=$(kubectl get pods -n m2m-rsp-sim -l app=orchestrator --no-headers -o custom-columns=":metadata.name" | tail -n1)
kubectl cp m2m-rsp-sim/$POD:/data ./results/large-scale/
```

**Expected Results**:
- Total provisioning time: 10-20 minutes for 200 devices
- SM-DP/SM-SR become bottleneck at high concurrency
- Memory usage scales linearly with device count

---

## 6. Latency Analysis

**Goal**: Deep dive into per-phase latency breakdown.

### Setup

```bash
./setup.sh --euicc-count 50 --hardware-profile C
./run-simulation.sh --iterations 30
```

### Prometheus Queries

```promql
# ES3 (Handshake) latency by quantile
histogram_quantile(0.50, rate(rsp_es3_duration_seconds_bucket[10m])) # P50
histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[10m])) # P95
histogram_quantile(0.99, rate(rsp_es3_duration_seconds_bucket[10m])) # P99

# ES8 (Profile Download) latency
histogram_quantile(0.95, rate(rsp_es8_duration_seconds_bucket[10m]))

# Activate latency
histogram_quantile(0.95, rate(rsp_activate_duration_seconds_bucket[10m]))

# Total end-to-end latency (sum of phases)
sum(rate(rsp_es3_duration_seconds_sum[10m])) +
sum(rate(rsp_es8_duration_seconds_sum[10m])) +
sum(rate(rsp_activate_duration_seconds_sum[10m]))
```

### Visualization

Create a Grafana dashboard or export to CSV:

```bash
# Export Prometheus data
curl -G 'http://localhost:9090/api/v1/query_range' \
  --data-urlencode 'query=histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[5m]))' \
  --data-urlencode 'start=2024-01-01T00:00:00Z' \
  --data-urlencode 'end=2024-01-01T01:00:00Z' \
  --data-urlencode 'step=15s' \
  > latency_es3_p95.json
```

**Expected Breakdown** (Profile C, no network emulation):
- ES3: 50-100ms (crypto handshake)
- ES8: 100-200ms (profile download & decrypt)
- Activate: 10-50ms (metadata update)
- **Total**: ~200-400ms per device

---

## Advanced: Custom Orchestrator

For specialized scenarios, modify the orchestrator:

```python
# k8s/orchestrator/fleet_orchestrator.py

# Example: Add retry logic
async def provision_profile_with_retry(self, euicc, use_pfs, max_retries=3):
    for attempt in range(max_retries):
        result = await self.provision_profile(euicc, use_pfs)
        if result["status"] == "success":
            return result
        logger.warning(f"Retry {attempt+1}/{max_retries} for {euicc['name']}")
    return result

# Example: Staggered provisioning
async def run_staggered_simulation(self, batch_size=10):
    euicc_list = self.discover_euicc_pods()
    for i in range(0, len(euicc_list), batch_size):
        batch = euicc_list[i:i+batch_size]
        logger.info(f"Provisioning batch {i//batch_size + 1}")
        tasks = [self.provision_profile(e) for e in batch]
        await asyncio.gather(*tasks)
        await asyncio.sleep(5)  # Pause between batches
```

Rebuild and redeploy:

```bash
cd k8s/orchestrator
docker build -t m2m-rsp/orchestrator:custom .
# Update job to use custom tag
```

---

## Tips and Best Practices

1. **Start small**: Test with 10 eUICCs before scaling to 100+
2. **Monitor resources**: Use `kubectl top pods` to watch CPU/memory
3. **Collect baselines**: Run with default settings before variations
4. **Export metrics**: Use `./collect-metrics.sh` after each test
5. **Clean state**: Run `./teardown.sh` between major config changes
6. **Network emulation**: Only enable when specifically testing network impact

---

For more information, see the main [README.md](README.md) or [QUICKSTART.md](QUICKSTART.md).
