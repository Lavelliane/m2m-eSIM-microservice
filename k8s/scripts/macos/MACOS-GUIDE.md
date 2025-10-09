# M2M RSP Simulation - macOS Guide

Complete guide for running the M2M RSP simulation on macOS with Docker Desktop, minikube, or kind.

## Table of Contents

- [Overview](#overview)
- [Prerequisites](#prerequisites)
- [Quick Start](#quick-start)
- [Available Scripts](#available-scripts)
- [Hardware Profiles](#hardware-profiles)
- [Performance Tuning](#performance-tuning)
- [Kubernetes Environments](#kubernetes-environments)
- [Monitoring & Metrics](#monitoring--metrics)
- [Troubleshooting](#troubleshooting)
- [Advanced Usage](#advanced-usage)

---

## Overview

This directory contains macOS-optimized scripts for the M2M RSP (Remote SIM Provisioning) simulation. These scripts have been adapted from the original Linux-based scripts to work seamlessly with macOS Kubernetes environments.

### Key Differences from Linux Scripts

- ✅ Removed microk8s-specific logic (microk8s doesn't run natively on macOS)
- ✅ Optimized for Docker Desktop for Mac (the default Kubernetes on macOS)
- ✅ Added support for minikube and kind (popular macOS alternatives)
- ✅ Better error handling for macOS-specific issues
- ✅ Improved Docker image handling for macOS
- ✅ All performance tuning features from `PERFORMANCE_TUNING.md` are fully supported

---

## Prerequisites

### Required

1. **Docker Desktop for Mac** (recommended)
   - Download: https://www.docker.com/products/docker-desktop
   - Enable Kubernetes: Settings → Kubernetes → Enable Kubernetes
   - Minimum resources: 4 CPU cores, 8GB RAM

   **OR**

   **minikube**
   ```bash
   brew install minikube
   minikube start --cpus=4 --memory=8192
   ```

   **OR**

   **kind** (Kubernetes in Docker)
   ```bash
   brew install kind
   kind create cluster
   ```

2. **kubectl**
   ```bash
   brew install kubectl
   ```

### Recommended

3. **jq** (for JSON parsing)
   ```bash
   brew install jq
   ```

4. **Prometheus** (for metrics visualization)
   - Included in the deployment, access via port-forward

### System Requirements

- macOS 11 (Big Sur) or later
- At least 4 CPU cores available to Docker
- At least 8GB RAM available to Docker
- 10GB free disk space

---

## Quick Start

### 1. Verify Prerequisites

```bash
# Check Docker is running
docker info

# Check kubectl is installed
kubectl version --client

# Check Kubernetes is available
kubectl cluster-info
```

### 2. Deploy the Simulation

```bash
cd k8s/scripts/macos

# Deploy with default settings (10 eUICC pods, Profile C)
./setup-macos.sh

# Or deploy with custom settings
./setup-macos.sh --euicc-count 20 --hardware-profile A
```

### 3. Verify Deployment

```bash
./verify-setup-macos.sh
```

### 4. Run Simulation

```bash
# Run 10 iterations
./run-simulation-macos.sh --iterations 10

# Run with Perfect Forward Secrecy enabled
./run-simulation-macos.sh --iterations 10 --use-pfs true
```

### 5. View Results

```bash
# View CSV results
cat /tmp/m2m-rsp-results/*.csv

# View JSON results with jq
cat /tmp/m2m-rsp-results/*.json | jq .

# View summary statistics
cat /tmp/m2m-rsp-results/*.json | jq '.[] | select(.status == "success") | .duration' | jq -s 'add/length'
```

### 6. Clean Up

```bash
./teardown-macos.sh
```

---

## Available Scripts

### `setup-macos.sh`

Deploy the M2M RSP simulation infrastructure to Kubernetes.

**Usage:**
```bash
./setup-macos.sh [OPTIONS]
```

**Options:**
- `--euicc-count N` - Number of eUICC pods to deploy (default: 10)
- `--hardware-profile P` - Hardware profile: A, B, C, D (default: C)
- `--network-profile P` - Network profile: none, nb-iot, lte (default: none)
- `--use-pfs BOOL` - Use Perfect Forward Secrecy: true/false (default: false)

**Examples:**
```bash
# Deploy with Profile A (Constrained IoT)
./setup-macos.sh --euicc-count 20 --hardware-profile A

# Deploy with 50 eUICC pods and Edge server resources
./setup-macos.sh --euicc-count 50 --hardware-profile C

# Deploy with PFS enabled by default
./setup-macos.sh --use-pfs true
```

---

### `run-simulation-macos.sh`

Run a fleet provisioning simulation across all deployed eUICC pods.

**Usage:**
```bash
./run-simulation-macos.sh [OPTIONS]
```

**Options:**
- `--iterations N` - Number of provisioning iterations (default: 10)
- `--use-pfs BOOL` - Use Perfect Forward Secrecy: true/false (default: false)
- `--timeout N` - Timeout per provisioning attempt in seconds (default: 15)

**Examples:**
```bash
# Run 20 iterations
./run-simulation-macos.sh --iterations 20

# Run with PFS and longer timeout
./run-simulation-macos.sh --iterations 10 --use-pfs true --timeout 30

# Quick test with 5 iterations
./run-simulation-macos.sh --iterations 5
```

**Results Location:**
- CSV files: `/tmp/m2m-rsp-results/*.csv`
- JSON files: `/tmp/m2m-rsp-results/*.json`

---

### `teardown-macos.sh`

Remove all simulation resources from Kubernetes and Docker.

**Usage:**
```bash
./teardown-macos.sh
```

**What Gets Removed:**
- ✓ Kubernetes namespace `m2m-rsp-sim`
- ✓ All pods, services, and deployments
- ✓ Configmaps and persistent volume claims
- ✓ Docker images (sm-dp, sm-sr, euicc, orchestrator)
- ✓ Docker containers with "m2m" in the name
- ✓ Docker volumes with "m2m" in the name
- ✓ Cached images (minikube/kind)
- ✓ Dangling images and unused networks

---

### `build-images-macos.sh`

Build Docker images and load them into your Kubernetes environment.

**Usage:**
```bash
./build-images-macos.sh [OPTIONS]
```

**Options:**
- `--registry REG` - Docker registry (e.g., docker.io/myuser)
- `--tag TAG` - Image tag (default: latest)

**Examples:**
```bash
# Build with default settings
./build-images-macos.sh

# Build with custom tag
./build-images-macos.sh --tag v1.0.0

# Build for custom registry
./build-images-macos.sh --registry myregistry.io/myuser
```

**Auto-detection:**
- Detects Docker Desktop, minikube, or kind automatically
- Loads images into the appropriate environment

---

### `verify-setup-macos.sh`

Verify that the simulation is properly deployed and healthy.

**Usage:**
```bash
./verify-setup-macos.sh
```

**What It Checks:**
- ✓ kubectl availability
- ✓ Docker running status
- ✓ Kubernetes environment detection
- ✓ Namespace existence
- ✓ Deployment health (sm-dp, sm-sr, prometheus)
- ✓ StatefulSet health (euicc)
- ✓ Service availability
- ✓ ConfigMap presence
- ✓ Pod status and errors
- ✓ Service connectivity
- ✓ Hardware profile detection

---

### `collect-metrics-macos.sh`

Collect Prometheus metrics and export to JSON files.

**Usage:**
```bash
./collect-metrics-macos.sh [OPTIONS]
```

**Options:**
- `--output DIR` - Output directory (default: ../../../data/k8s-metrics)

**Examples:**
```bash
# Collect metrics to default location
./collect-metrics-macos.sh

# Collect to custom directory
./collect-metrics-macos.sh --output ~/metrics/$(date +%Y%m%d)
```

**Collected Metrics:**
- CPU usage (sm-dp, sm-sr, euicc)
- Memory usage (all services)
- Latency histograms (es3, es5, es8, activate)
- Success/failure rates
- HTTP request counts

---

## Hardware Profiles

Hardware profiles simulate different deployment environments with realistic resource constraints. See `../../PERFORMANCE_TUNING.md` for detailed information.

### Profile A: Constrained IoT

**Use Case:** Battery-powered sensors, low-power MCU-based devices

**Resources:**
- SM-DP/SR: 100m CPU, 128Mi RAM
- eUICC: 50m CPU, 64Mi RAM
- Workers: 1 (no concurrency)

**Expected Performance:**
- High CPU throttling under load
- 20-40% timeout rate with 10+ concurrent eUICCs
- 2-5x slower than Profile C
- Success rate: 60-80%

**Deploy:**
```bash
./setup-macos.sh --euicc-count 20 --hardware-profile A
```

---

### Profile B: Embedded Gateway

**Use Case:** Industrial gateways, edge devices with moderate resources

**Resources:**
- SM-DP: 1 CPU, 1Gi RAM
- SM-SR: 500m CPU, 512Mi RAM
- eUICC: 500m CPU, 512Mi RAM
- Workers: 1

**Expected Performance:**
- Moderate resource usage
- <10% timeout rate under normal load
- Good performance for small fleets
- Success rate: 85-95%

**Deploy:**
```bash
./setup-macos.sh --euicc-count 30 --hardware-profile B
```

---

### Profile C: Edge Server

**Use Case:** Edge computing servers, regional data centers

**Resources:**
- SM-DP: 2 CPU, 4Gi RAM
- SM-SR: 2 CPU, 2Gi RAM
- eUICC: 1 CPU, 1Gi RAM
- Workers: 1

**Expected Performance:**
- Low resource usage (20-30% of limits)
- >95% success rate
- Sub-second phase timings
- Handles large fleets efficiently
- Success rate: >95%

**Deploy:**
```bash
./setup-macos.sh --euicc-count 50 --hardware-profile C
```

---

### Profile D: Cloud

**Use Case:** Cloud data centers, unlimited resources

**Resources:**
- SM-DP: 4 CPU, 8Gi RAM
- SM-SR: 4 CPU, 4Gi RAM
- eUICC: 2 CPU, 2Gi RAM
- Workers: 1

**Expected Performance:**
- Minimal resource usage
- >98% success rate
- Very fast provisioning
- Can handle very large fleets
- Success rate: >98%

**Deploy:**
```bash
./setup-macos.sh --euicc-count 100 --hardware-profile D
```

---

## Performance Tuning

All performance tuning features from `../../PERFORMANCE_TUNING.md` are fully supported in the macOS scripts.

### Key Features

1. **Realistic Resource Constraints**
   - Kubernetes resource limits enforced via cgroups
   - CPU throttling occurs naturally under load
   - Memory limits cause OOM if exceeded

2. **Worker Process Control**
   - All profiles use 1 worker for fair comparison
   - Simulates stateful session management
   - No artificial concurrency advantage

3. **Reduced Timeout Values**
   - Orchestrator: 15s (down from 30s)
   - ES3: 10s (down from 20s)
   - ES8: 15s (down from 30s)
   - Faster failure detection

4. **Uvicorn Keep-Alive**
   - 5-second keep-alive timeout
   - Reduces connection pool overhead
   - More realistic for IoT devices

### Verifying Performance Differences

```bash
# Deploy Profile A (Constrained)
./setup-macos.sh --euicc-count 20 --hardware-profile A
./run-simulation-macos.sh --iterations 10

# Save results
cp /tmp/m2m-rsp-results/*.csv ~/results-profile-a/

# Clean up and deploy Profile C (Edge)
./teardown-macos.sh
./setup-macos.sh --euicc-count 20 --hardware-profile C
./run-simulation-macos.sh --iterations 10

# Compare results
diff ~/results-profile-a/ /tmp/m2m-rsp-results/
```

### Monitoring Resources

```bash
# Real-time resource monitoring
watch kubectl top pods -n m2m-rsp-sim

# Check resource limits
kubectl describe pod -n m2m-rsp-sim -l app=euicc | grep -A5 "Limits:"

# View resource usage over time
kubectl top pods -n m2m-rsp-sim --containers
```

---

## Kubernetes Environments

### Docker Desktop for Mac (Recommended)

**Pros:**
- ✅ Easy setup (enable in preferences)
- ✅ Direct image access (no import needed)
- ✅ Good performance
- ✅ Integrated with macOS

**Setup:**
1. Open Docker Desktop preferences
2. Go to "Kubernetes" tab
3. Check "Enable Kubernetes"
4. Apply & Restart

**Resource Settings:**
- Settings → Resources
- CPUs: 4+ (6-8 recommended)
- Memory: 8GB+ (12-16GB recommended)

---

### minikube

**Pros:**
- ✅ Lightweight
- ✅ Good for testing
- ✅ Supports multiple drivers

**Setup:**
```bash
# Install minikube
brew install minikube

# Start with adequate resources
minikube start --cpus=4 --memory=8192 --disk-size=20g

# Enable metrics-server (optional)
minikube addons enable metrics-server
```

**Image Loading:**
```bash
# Scripts handle this automatically, but manual command:
minikube image load docker.io/m2m-rsp/sm-dp:latest
```

**Accessing Results:**
```bash
# Results are in minikube VM
minikube ssh 'cat /tmp/m2m-rsp-results/*.csv'

# Or copy from minikube
minikube ssh 'tar -czf /tmp/results.tar.gz /tmp/m2m-rsp-results'
minikube cp minikube:/tmp/results.tar.gz ~/results.tar.gz
```

---

### kind (Kubernetes in Docker)

**Pros:**
- ✅ Very fast startup
- ✅ Good for CI/CD
- ✅ Multi-node clusters

**Setup:**
```bash
# Install kind
brew install kind

# Create cluster
kind create cluster --name m2m-rsp

# Create multi-node cluster (advanced)
cat <<EOF | kind create cluster --config=-
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
- role: control-plane
- role: worker
- role: worker
EOF
```

**Image Loading:**
```bash
# Scripts handle this automatically, but manual command:
kind load docker-image docker.io/m2m-rsp/sm-dp:latest
```

---

## Monitoring & Metrics

### Prometheus

**Access Prometheus UI:**
```bash
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim
```

Then open: http://localhost:9090

**Useful Queries:**
```promql
# CPU usage by service
rate(process_cpu_seconds_total[5m])

# Memory usage
process_resident_memory_bytes

# Provisioning success rate
rate(rsp_provisioning_total{status="success"}[5m])

# P95 latency by phase
histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[5m]))

# Error rate
rate(rsp_provisioning_total{status="error"}[5m])
```

---

### Kubernetes Metrics

**Real-time Pod Metrics:**
```bash
# All pods
kubectl top pods -n m2m-rsp-sim

# Specific service
kubectl top pods -n m2m-rsp-sim -l app=euicc

# With containers
kubectl top pods -n m2m-rsp-sim --containers

# Watch in real-time
watch kubectl top pods -n m2m-rsp-sim
```

**Resource Usage History:**
```bash
# Get pod resource requests and limits
kubectl describe pods -n m2m-rsp-sim | grep -A5 "Requests\|Limits"

# Check for throttling
kubectl describe pod <pod-name> -n m2m-rsp-sim | grep -i throttl
```

---

### Logs

**View Logs:**
```bash
# All sm-dp logs
kubectl logs -l app=sm-dp -n m2m-rsp-sim

# Follow logs
kubectl logs -l app=sm-dp -n m2m-rsp-sim -f

# Last 100 lines
kubectl logs -l app=euicc -n m2m-rsp-sim --tail=100

# Logs from specific pod
kubectl logs euicc-0 -n m2m-rsp-sim

# Logs from all eUICC pods
kubectl logs -l app=euicc -n m2m-rsp-sim --prefix=true

# Save logs to file
kubectl logs -l app=sm-dp -n m2m-rsp-sim > sm-dp.log
```

---

## Troubleshooting

### kubectl not found

**Problem:** `kubectl: command not found`

**Solution:**
```bash
# Install via Homebrew
brew install kubectl

# Or enable in Docker Desktop
# Settings → Kubernetes → Enable Kubernetes
```

---

### Docker not running

**Problem:** `Cannot connect to the Docker daemon`

**Solution:**
1. Open Docker Desktop application
2. Wait for Docker to start (whale icon in menu bar)
3. Verify: `docker info`

---

### Kubernetes not enabled

**Problem:** `The connection to the server localhost:8080 was refused`

**Solution:**

For Docker Desktop:
1. Open Docker Desktop preferences
2. Go to Kubernetes tab
3. Enable Kubernetes
4. Click "Apply & Restart"

For minikube:
```bash
minikube start
```

---

### Pods stuck in Pending

**Problem:** Pods remain in `Pending` state

**Possible Causes:**
1. Insufficient resources
2. Image pull issues
3. Storage issues

**Solutions:**

Check pod status:
```bash
kubectl describe pod <pod-name> -n m2m-rsp-sim
```

Increase Docker resources:
- Docker Desktop → Settings → Resources
- Increase CPUs to 6-8
- Increase Memory to 12-16GB

Check image availability:
```bash
docker images | grep m2m-rsp
./build-images-macos.sh
```

---

### Pods stuck in ImagePullBackOff

**Problem:** `ImagePullBackOff` or `ErrImagePull`

**Solution:**

Rebuild and reload images:
```bash
./build-images-macos.sh
```

Check image pull policy:
```bash
kubectl get pod <pod-name> -n m2m-rsp-sim -o jsonpath='{.spec.containers[0].imagePullPolicy}'
```

Should be `IfNotPresent` or `Never` for local images.

---

### Port already in use

**Problem:** `bind: address already in use`

**Solution:**

Find and kill process using the port:
```bash
# Find process on port 9090
lsof -ti:9090 | xargs kill

# Or for port 8001
lsof -ti:8001 | xargs kill
```

---

### Simulation timeouts

**Problem:** High timeout rate in results

**Possible Causes:**
1. Resource constraints (expected for Profile A)
2. Docker resource limits too low
3. Network issues

**Solutions:**

Check resource usage:
```bash
kubectl top pods -n m2m-rsp-sim
```

Increase Docker resources or use higher profile:
```bash
./teardown-macos.sh
./setup-macos.sh --hardware-profile C
```

Increase timeout:
```bash
./run-simulation-macos.sh --iterations 10 --timeout 30
```

---

### Results directory empty

**Problem:** No files in `/tmp/m2m-rsp-results/`

**Solution:**

Check orchestrator logs:
```bash
kubectl logs -l job-name=euicc-fleet-test -n m2m-rsp-sim
```

Check if job completed:
```bash
kubectl get jobs -n m2m-rsp-sim
```

Verify hostPath mount (for minikube):
```bash
minikube ssh 'ls -la /tmp/m2m-rsp-results/'
```

---

### Metrics not available

**Problem:** `verify-setup-macos.sh` shows "Metrics API not available"

**Solution:**

This is expected if metrics-server is not installed. Resource metrics will not be collected, but the simulation will still work.

To enable metrics:

For minikube:
```bash
minikube addons enable metrics-server
```

For kind:
```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
```

For Docker Desktop:
```bash
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

# Fix TLS issues on Docker Desktop
kubectl patch deployment metrics-server -n kube-system --type='json' -p='[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
```

---

## Advanced Usage

### Custom Network Profiles

Simulate different network conditions (requires `tc` - traffic control):

```bash
# NB-IoT profile (high latency, low bandwidth)
./setup-macos.sh --network-profile nb-iot

# LTE profile (moderate latency, high bandwidth)
./setup-macos.sh --network-profile lte
```

**Note:** Network profiles require additional setup on macOS and may not work with all Kubernetes environments.

---

### Multiple Simulations

Run multiple simulations with different configurations:

```bash
#!/bin/bash
for profile in A B C D; do
    echo "Testing profile $profile"
    ./teardown-macos.sh
    ./setup-macos.sh --euicc-count 20 --hardware-profile $profile
    ./run-simulation-macos.sh --iterations 10
    cp /tmp/m2m-rsp-results/*.csv ~/results-profile-$profile/
done
```

---

### Custom Resource Limits

Manually adjust resource limits after deployment:

```bash
# Increase eUICC CPU limit
kubectl set resources statefulset euicc -n m2m-rsp-sim \
  --limits=cpu=100m,memory=128Mi \
  --requests=cpu=50m,memory=64Mi

# Check current limits
kubectl describe statefulset euicc -n m2m-rsp-sim | grep -A5 "Limits"
```

---

### Export Metrics to CSV

Convert JSON metrics to CSV:

```bash
./collect-metrics-macos.sh --output ~/metrics

# Parse with jq
cat ~/metrics/*.json | jq -r '.data.result[] | [.metric.job, .value[1]] | @csv' > metrics.csv
```

---

### Continuous Monitoring

Set up continuous monitoring during simulation:

```bash
# Terminal 1: Run simulation
./run-simulation-macos.sh --iterations 100

# Terminal 2: Monitor resources
watch kubectl top pods -n m2m-rsp-sim

# Terminal 3: Follow logs
kubectl logs -l app=sm-dp -n m2m-rsp-sim -f

# Terminal 4: Watch pod status
kubectl get pods -n m2m-rsp-sim -w
```

---

### Debugging Failed Pods

```bash
# Get pod events
kubectl describe pod <pod-name> -n m2m-rsp-sim

# Get previous logs (if pod restarted)
kubectl logs <pod-name> -n m2m-rsp-sim --previous

# Execute commands in pod
kubectl exec -it <pod-name> -n m2m-rsp-sim -- /bin/sh

# Check environment variables
kubectl exec <pod-name> -n m2m-rsp-sim -- env
```

---

## References

### Documentation

- [Main README](../../../README.md) - Project overview
- [Performance Tuning Guide](../../PERFORMANCE_TUNING.md) - Detailed performance tuning
- [Setup Guide](../../SETUP_GUIDE.md) - General setup instructions
- [Metrics Guide](../../METRICS_GUIDE.md) - Metrics and monitoring

### External Links

- [Docker Desktop for Mac](https://docs.docker.com/desktop/mac/)
- [kubectl Documentation](https://kubernetes.io/docs/reference/kubectl/)
- [Kubernetes on Docker Desktop](https://docs.docker.com/desktop/kubernetes/)
- [minikube Documentation](https://minikube.sigs.k8s.io/docs/)
- [kind Documentation](https://kind.sigs.k8s.io/)
- [Prometheus](https://prometheus.io/)

---

## Support

For issues or questions:

1. Check the [Troubleshooting](#troubleshooting) section
2. Review the logs: `kubectl logs -l app=sm-dp -n m2m-rsp-sim`
3. Verify setup: `./verify-setup-macos.sh`
4. Check Docker resources: Docker Desktop → Settings → Resources

---

**Last Updated:** 2025-10-08  
**Compatible With:** macOS 11+ (Intel and Apple Silicon)  
**Version:** 1.0.0

