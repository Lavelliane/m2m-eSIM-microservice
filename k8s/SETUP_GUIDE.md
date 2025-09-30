# Complete Setup Guide - M2M RSP Kubernetes Simulation

## 🚀 Quick Start (2 Commands)

```bash
cd k8s/scripts

# 1. Setup everything (builds, imports, deploys)
./setup.sh

# 2. Run simulation
./run-simulation.sh --iterations 10

# 3. Clean up everything
./teardown.sh
```

That's it! The scripts handle everything automatically.

---

## 📋 What Each Script Does

### `setup.sh` - All-in-One Setup

**Single command that does everything:**

```bash
./setup.sh [OPTIONS]
```

**Automatic steps performed:**
1. ✅ **Detects** your Kubernetes environment (microk8s/kubectl/minikube/kind)
2. ✅ **Builds** all 4 Docker images:
   - `docker.io/m2m-rsp/sm-dp:latest`
   - `docker.io/m2m-rsp/sm-sr:latest`
   - `docker.io/m2m-rsp/euicc:latest`
   - `docker.io/m2m-rsp/orchestrator:latest`
3. ✅ **Imports** images into your Kubernetes environment
4. ✅ **Creates** namespace and configmaps
5. ✅ **Deploys** all services (SM-DP, SM-SR, eUICCs, Prometheus)
6. ✅ **Waits** for pods to be ready

**Options:**
```bash
--euicc-count N          # Number of eUICC pods (default: 10)
--hardware-profile P     # A, B, C, or D (default: C)
--network-profile P      # none, lte, or nb-iot (default: none)
--use-pfs BOOL          # true or false (default: false)
```

**Examples:**
```bash
# Default: 10 eUICCs, profile C, no network emulation
./setup.sh

# Large fleet with constrained resources
./setup.sh --euicc-count 100 --hardware-profile A

# LTE network simulation
./setup.sh --euicc-count 50 --network-profile lte

# Test PFS cryptography
./setup.sh --use-pfs true
```

---

### `run-simulation.sh` - Fleet Simulation

**Runs realistic provisioning simulation:**

```bash
./run-simulation.sh [OPTIONS]
```

**What it does:**
1. ✅ Discovers all eUICC pods
2. ✅ Creates orchestrator job
3. ✅ Runs N provisioning iterations
4. ✅ Each eUICC handles ONE session at a time (realistic)
5. ✅ Exports results to JSON and CSV

**Options:**
```bash
--iterations N      # Number of provisioning cycles (default: 10)
--use-pfs BOOL     # Use PFS cryptography (default: false)
```

**Examples:**
```bash
# Run 10 iterations with PSK
./run-simulation.sh --iterations 10 --use-pfs false

# Run 20 iterations with PFS
./run-simulation.sh --iterations 20 --use-pfs true
```

---

### `teardown.sh` - Complete Cleanup

**Removes everything:**

```bash
./teardown.sh
```

**What it removes:**
1. ✅ All Kubernetes resources:
   - Namespace `m2m-rsp-sim`
   - All pods, services, deployments
   - ConfigMaps
   - RBAC resources
2. ✅ All Docker images:
   - `docker.io/m2m-rsp/sm-dp:latest`
   - `docker.io/m2m-rsp/sm-sr:latest`
   - `docker.io/m2m-rsp/euicc:latest`
   - `docker.io/m2m-rsp/orchestrator:latest`
3. ✅ All Docker containers with "m2m" in name
4. ✅ Images from Kubernetes (microk8s/minikube/kind)
5. ✅ Dangling Docker images

**Confirmation required** - you'll be asked to confirm before deletion.

---

### `verify-setup.sh` - Health Check

**Verifies deployment:**

```bash
./verify-setup.sh
```

**Checks:**
- ✅ Kubernetes environment detected
- ✅ Namespace exists
- ✅ Deployments are ready
- ✅ StatefulSet is ready
- ✅ Services exist
- ✅ ConfigMaps exist
- ✅ Pods are running
- ✅ Service accessibility

---

### `collect-metrics.sh` - Export Metrics

**Exports Prometheus metrics:**

```bash
./collect-metrics.sh [--output DIR]
```

**What it does:**
1. ✅ Port-forwards to Prometheus
2. ✅ Queries metrics via API
3. ✅ Exports to JSON files
4. ✅ Saves to specified directory

---

### `build-images.sh` - Manual Build (Optional)

**Note:** `setup.sh` now calls this automatically, so you rarely need to run it manually.

```bash
./build-images.sh [OPTIONS]
```

**Options:**
```bash
--registry REG    # Docker registry (e.g., docker.io/myuser)
--tag TAG        # Image tag (default: latest)
```

---

## 🎯 Common Workflows

### Workflow 1: Quick Test

```bash
cd k8s/scripts
./setup.sh                          # Setup with defaults
./run-simulation.sh --iterations 5  # Quick test
./teardown.sh                       # Clean up
```

### Workflow 2: Performance Comparison

```bash
# Test PSK mode
./setup.sh --euicc-count 30
./run-simulation.sh --iterations 20 --use-pfs false

# Test PFS mode
./teardown.sh
./setup.sh --euicc-count 30 --use-pfs true
./run-simulation.sh --iterations 20 --use-pfs true

# Compare results in Prometheus or exported CSV
```

### Workflow 3: Scalability Testing

```bash
# Start small
./setup.sh --euicc-count 10
./run-simulation.sh --iterations 10

# Scale up
kubectl scale statefulset euicc --replicas=50 -n m2m-rsp-sim
./run-simulation.sh --iterations 10

# Scale more
kubectl scale statefulset euicc --replicas=100 -n m2m-rsp-sim
./run-simulation.sh --iterations 5

# Clean up
./teardown.sh
```

### Workflow 4: Network Impact Analysis

```bash
# Baseline (no network emulation)
./setup.sh --network-profile none --euicc-count 20
./run-simulation.sh --iterations 15
./collect-metrics.sh --output ./results/baseline

# LTE network
./teardown.sh
./setup.sh --network-profile lte --euicc-count 20
./run-simulation.sh --iterations 15
./collect-metrics.sh --output ./results/lte

# NB-IoT network
./teardown.sh
./setup.sh --network-profile nb-iot --euicc-count 20
./run-simulation.sh --iterations 15
./collect-metrics.sh --output ./results/nb-iot

# Compare results
```

---

## 🔧 Environment Detection

All scripts automatically detect your Kubernetes environment:

### For microk8s Users:
```bash
# Scripts automatically use: microk8s kubectl
./setup.sh
./run-simulation.sh
```

### For Standard kubectl Users:
```bash
# Scripts automatically use: kubectl
./setup.sh
./run-simulation.sh
```

### For minikube Users:
```bash
# Scripts automatically detect minikube
./setup.sh  # Images loaded via: minikube image load
```

### For kind Users:
```bash
# Scripts automatically detect kind
./setup.sh  # Images loaded via: kind load docker-image
```

---

## 📊 Monitoring

### Access Prometheus

```bash
# Port-forward (works with any K8s environment)
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim

# Or for microk8s
microk8s kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim

# Visit: http://localhost:9090
```

### Useful Prometheus Queries

```promql
# CPU usage by service
rate(process_cpu_seconds_total[5m])

# Memory usage
process_resident_memory_bytes

# P95 latency for ES3 handshake
histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[5m]))

# Successful provisions per second
rate(rsp_activate_total{status="success"}[5m])
```

### View Logs

```bash
# SM-DP logs
kubectl logs -f -l app=sm-dp -n m2m-rsp-sim

# eUICC logs (specific pod)
kubectl logs -f euicc-0 -n m2m-rsp-sim

# Orchestrator logs
kubectl logs -f -l app=orchestrator -n m2m-rsp-sim
```

---

## 🐛 Troubleshooting

### Pods Not Starting

```bash
# Check pod status
kubectl get pods -n m2m-rsp-sim

# Describe problematic pod
kubectl describe pod <pod-name> -n m2m-rsp-sim

# View logs
kubectl logs <pod-name> -n m2m-rsp-sim
```

### Images Not Found

```bash
# Re-run setup (it rebuilds and imports)
./teardown.sh
./setup.sh
```

### Cleanup Issues

```bash
# Force delete namespace
kubectl delete namespace m2m-rsp-sim --force --grace-period=0

# Manually remove Docker images
docker rmi $(docker images | grep m2m-rsp | awk '{print $3}')
```

---

## 📚 Additional Resources

- **[QUICKSTART.md](QUICKSTART.md)** - 5-minute getting started
- **[README.md](README.md)** - Complete documentation
- **[EXAMPLES.md](EXAMPLES.md)** - Detailed scenarios
- **[CHANGELOG.md](CHANGELOG.md)** - Recent updates
- **[INDEX.md](INDEX.md)** - File inventory

---

## ✅ Summary

**One command to set up everything:**
```bash
./setup.sh
```

**One command to run simulation:**
```bash
./run-simulation.sh --iterations 10
```

**One command to clean up everything:**
```bash
./teardown.sh
```

Simple, automated, and works with any Kubernetes environment! 🚀
