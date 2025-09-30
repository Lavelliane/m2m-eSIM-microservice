# Quick Start Guide - Kubernetes M2M RSP Simulation

Get up and running with the Kubernetes-based M2M RSP simulation in 5 minutes!

## Prerequisites Check

```bash
# Check kubectl
kubectl version --client

# Check cluster access
kubectl get nodes

# Check Docker
docker --version
```

## Step-by-Step Guide

### 1. One-Command Setup (5-7 minutes)

```bash
cd k8s/scripts
./setup.sh
```

**This single command does everything:**
- ✅ Builds all 4 Docker images (sm-dp, sm-sr, euicc, orchestrator)
- ✅ Auto-detects your Kubernetes environment (microk8s/kubectl/minikube/kind)
- ✅ Imports images into Kubernetes
- ✅ Deploys all resources (namespace, services, pods)
- ✅ Waits for pods to be ready

**With options:**
```bash
# Deploy with 50 eUICCs, hardware profile B, LTE network
./setup.sh --euicc-count 50 --hardware-profile B --network-profile lte

# Deploy with PFS (Perfect Forward Secrecy)
./setup.sh --use-pfs true
```

### 2. Verify Deployment

```bash
# Check pod status
kubectl get pods -n m2m-rsp-sim
# Or for microk8s: microk8s kubectl get pods -n m2m-rsp-sim
```

Expected output:
```
NAME                          READY   STATUS    RESTARTS   AGE
euicc-0                       1/1     Running   0          30s
euicc-1                       1/1     Running   0          30s
...
sm-dp-xxxxxxxxx-xxxxx         1/1     Running   0          45s
sm-sr-xxxxxxxxx-xxxxx         1/1     Running   0          45s
prometheus-xxxxxxxxx-xxxxx    1/1     Running   0          30s
```

### 3. Run Your First Simulation (1 minute)

```bash
# Run 5 iterations with PSK mode
./run-simulation.sh --iterations 5 --use-pfs false
```

Watch the logs stream in real-time! You'll see:
```
==========================================
M2M RSP eUICC Fleet Orchestrator
==========================================
Discovered 10 running eUICC pods

Iteration 1/5
Complete: 10/10 success in 3.45s

Iteration 2/5
Complete: 10/10 success in 3.21s
...
```

### 4. View Results

The simulation results are shown in the logs! The summary includes:
- Total provisioning attempts
- Success rate
- Average, min, max duration

**To view the complete logs:**
```bash
# Get the most recent orchestrator pod
POD=$(kubectl get pods -n m2m-rsp-sim -l job-name=euicc-fleet-test --no-headers -o custom-columns=":metadata.name" | head -n1)

# View full logs
kubectl logs $POD -n m2m-rsp-sim

# Or for microk8s
POD=$(microk8s kubectl get pods -n m2m-rsp-sim -l job-name=euicc-fleet-test --no-headers -o custom-columns=":metadata.name" | head -n1)
microk8s kubectl logs $POD -n m2m-rsp-sim
```

**Example output:**
```
STATISTICS:
Total: 100, Success: 100 (100.0%)
Duration: avg=0.13s, min=0.12s, max=0.14s
```

### 5. Access Prometheus

```bash
# Port-forward Prometheus
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim &

# Open in browser
xdg-open http://localhost:9090  # Linux
# or open http://localhost:9090  # macOS
```

Try these queries:
```promql
# CPU usage by service
rate(process_cpu_seconds_total[5m])

# P95 latency for profile downloads
histogram_quantile(0.95, rate(rsp_es8_duration_seconds_bucket[5m]))

# Success rate
rate(rsp_activate_total{status="success"}[5m])
```

### 6. Scale Up (Optional)

```bash
# Scale to 50 eUICCs
kubectl scale statefulset euicc --replicas=50 -n m2m-rsp-sim

# Wait for pods
kubectl wait --for=condition=ready pod -l app=euicc -n m2m-rsp-sim --timeout=300s

# Run another simulation
./run-simulation.sh --iterations 10
```

### 7. Complete Cleanup

```bash
./teardown.sh
```

**This removes everything:**
- ✅ All Kubernetes resources (pods, services, deployments, namespace)
- ✅ All Docker images (sm-dp, sm-sr, euicc, orchestrator)
- ✅ All Docker containers
- ✅ Images from microk8s/minikube/kind (if applicable)
- ✅ Dangling images

## Common Scenarios

### Scenario 1: Test PFS vs PSK Performance

```bash
# Setup once
./setup.sh --euicc-count 20

# Test PSK mode
./run-simulation.sh --iterations 10 --use-pfs false

# Test PFS mode
./run-simulation.sh --iterations 10 --use-pfs true

# Compare results in Prometheus
```

### Scenario 2: Simulate Constrained IoT Devices

```bash
# Deploy with hardware profile A (very limited resources)
./setup.sh --hardware-profile A --euicc-count 30

# Run simulation
./run-simulation.sh --iterations 5
```

### Scenario 3: Simulate NB-IoT Network

```bash
# Deploy with NB-IoT network profile (high latency, low bandwidth)
./setup.sh --network-profile nb-iot --euicc-count 15

# Run simulation (will be slower due to network conditions)
./run-simulation.sh --iterations 5
```

### Scenario 4: Large-Scale Test (100+ eUICCs)

```bash
# Use constrained profile to fit more devices
./setup.sh --hardware-profile A --euicc-count 100

# Run with fewer iterations
./run-simulation.sh --iterations 3
```

## Troubleshooting

### Pods won't start

```bash
# Check pod status
kubectl describe pod -n m2m-rsp-sim <pod-name>

# Check logs
kubectl logs -n m2m-rsp-sim <pod-name>

# Common issue: Image pull errors
# Solution: Make sure images are built locally
cd k8s/scripts && ./build-images.sh
```

### Orchestrator can't find pods

```bash
# Check RBAC
kubectl get serviceaccount euicc-orchestrator -n m2m-rsp-sim
kubectl get role pod-reader -n m2m-rsp-sim

# Redeploy RBAC
kubectl apply -f ../06-orchestrator-rbac.yaml
```

### Out of resources

```bash
# Check cluster resources
kubectl top nodes

# Solution: Use smaller hardware profile
./teardown.sh
./setup.sh --hardware-profile A --euicc-count 10
```

## Next Steps

- Read the full [README.md](README.md) for detailed documentation
- Explore hardware profiles in `overlays/`
- Customize the orchestrator in `orchestrator/fleet_orchestrator.py`
- Check Prometheus metrics at http://localhost:9090

## Quick Reference

| Command | Description |
|---------|-------------|
| `./setup.sh` | Deploy infrastructure |
| `./run-simulation.sh` | Run fleet simulation |
| `./collect-metrics.sh` | Export metrics to CSV |
| `./teardown.sh` | Remove all resources |
| `kubectl get pods -n m2m-rsp-sim` | Check pod status |
| `kubectl logs -f <pod> -n m2m-rsp-sim` | Follow logs |
| `kubectl scale statefulset euicc --replicas=N -n m2m-rsp-sim` | Scale eUICCs |

Happy simulating! 🚀
