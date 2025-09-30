# Kubernetes Deployment - Implementation Summary

## ✅ What Was Created

A complete Kubernetes-based M2M RSP simulation infrastructure has been created in the `k8s/` directory with the following components:

### 📁 Directory Structure

```
k8s/
├── 00-namespace.yaml              # Kubernetes namespace definition
├── 01-configmap.yaml              # Configuration (PSK, profiles, network)
├── 02-sm-dp.yaml                  # SM-DP Deployment + Service (1 replica)
├── 03-sm-sr.yaml                  # SM-SR Deployment + Service (1 replica)
├── 04-euicc.yaml                  # eUICC StatefulSet (N replicas, default 10)
├── 05-prometheus.yaml             # Prometheus + ConfigMap + RBAC
├── 06-orchestrator-rbac.yaml      # RBAC for orchestrator pod discovery
├── 07-orchestrator-job.yaml       # Job template for fleet orchestrator
│
├── orchestrator/
│   ├── fleet_orchestrator.py     # Python orchestrator (realistic simulation)
│   ├── Dockerfile                 # Container image for orchestrator
│   └── requirements.txt           # Python dependencies
│
├── overlays/
│   ├── profile-a/                 # Hardware profile A (constrained IoT)
│   ├── profile-b/                 # Hardware profile B (embedded gateway)
│   └── profile-d/                 # Hardware profile D (cloud)
│
├── scripts/
│   ├── setup.sh                   # ⭐ Deploy entire infrastructure
│   ├── teardown.sh                # ⭐ Remove all resources
│   ├── run-simulation.sh          # ⭐ Run fleet simulation
│   ├── verify-setup.sh            # Health check deployment
│   ├── build-images.sh            # Build Docker images
│   └── collect-metrics.sh         # Export Prometheus metrics
│
├── README.md                      # Complete documentation
├── QUICKSTART.md                  # 5-minute getting started guide
├── EXAMPLES.md                    # Example scenarios and use cases
└── .gitignore                     # Git ignore patterns
```

---

## 🎯 Key Improvements Over Docker Compose

### 1. **Realistic Architecture**
- **Before**: 1 SM-DP + 1 SM-SR + 1 eUICC (k6 bombards single eUICC)
- **After**: 1 SM-DP + 1 SM-SR + N eUICCs (10-1000+, each handles ONE session)

### 2. **True Fleet Simulation**
- Each eUICC is an independent pod
- One provisioning session per eUICC at a time
- Realistic concurrency patterns

### 3. **Scalability**
- Easy scaling: `kubectl scale statefulset euicc --replicas=100`
- Dynamic discovery via Kubernetes API
- Hardware profiles A/B/C/D for resource constraints

### 4. **Per-Entity Metrics**
- Individual pod-level CPU, memory, latency tracking
- Prometheus with pod discovery and labels
- Per-eUICC performance analysis

### 5. **Network Emulation**
- Configurable via ConfigMap
- Supports none, nb-iot, lte profiles
- Can be applied via DaemonSet (optional)

---

## 🚀 Quick Start Commands

### Initial Setup (5 minutes)

```bash
cd k8s/scripts

# Build images
./build-images.sh

# Deploy with 10 eUICCs (default)
./setup.sh

# Verify deployment
./verify-setup.sh
```

### Run First Simulation

```bash
# Run 10 provisioning iterations
./run-simulation.sh --iterations 10 --use-pfs false

# Watch logs stream in real-time
```

### Scale Fleet

```bash
# Scale to 50 eUICCs
kubectl scale statefulset euicc --replicas=50 -n m2m-rsp-sim

# Run simulation with larger fleet
./run-simulation.sh --iterations 5
```

### Access Metrics

```bash
# Port-forward Prometheus
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim

# Visit http://localhost:9090
```

### Clean Up

```bash
./teardown.sh
```

---

## 📊 Architecture Diagram

```
                    ┌──────────────────┐
                    │   Prometheus     │
                    │   :9090          │
                    └────────┬─────────┘
                             │ (scrapes /metrics)
                    ┌────────┴─────────┐
                    │                  │
         ┌──────────▼─────────┐   ┌───▼──────────────┐
         │      SM-DP         │   │     SM-SR        │
         │  (1 Deployment)    │◄──┤  (1 Deployment)  │
         │    Port 8001       │   │   Port 8002      │
         └────────────────────┘   └───┬──────────────┘
                                      │
                    ┌─────────────────┴─────────────────┐
                    │                                   │
         ┌──────────▼────┐   ┌──────────▼────┐   ┌────▼──────────┐
         │   eUICC-0      │   │   eUICC-1      │   │   eUICC-N     │
         │ (StatefulSet)  │   │ (StatefulSet)  │...│ (StatefulSet) │
         │   Port 8003    │   │   Port 8003    │   │   Port 8003   │
         └────────────────┘   └────────────────┘   └───────────────┘
                    │                                   │
                    └────────────┬──────────────────────┘
                                 │
                    ┌────────────▼──────────┐
                    │  Fleet Orchestrator   │
                    │  (Kubernetes Job)     │
                    │  • Discovers pods     │
                    │  • 1 session/eUICC    │
                    │  • Exports results    │
                    └───────────────────────┘
```

---

## 🔧 Configuration Options

### Hardware Profiles

Apply different resource constraints:

```bash
# Profile A: Constrained IoT (0.1-0.2 CPU)
./setup.sh --hardware-profile A --euicc-count 30

# Profile B: Embedded Gateway (0.5-1 CPU)
./setup.sh --hardware-profile B --euicc-count 20

# Profile C: Edge Server (1-2 CPU) - DEFAULT
./setup.sh --hardware-profile C --euicc-count 10

# Profile D: Cloud (2-4 CPU)
./setup.sh --hardware-profile D --euicc-count 10
```

### Network Profiles

Simulate IoT network conditions:

```bash
# No network emulation (default)
./setup.sh --network-profile none

# LTE: 100ms latency, 0.5% loss, 1 Mbit/s
./setup.sh --network-profile lte

# NB-IoT: 250ms latency, 1% loss, 50 Kbit/s
./setup.sh --network-profile nb-iot
```

### Cryptographic Variants

```bash
# PSK mode (no PFS)
./run-simulation.sh --use-pfs false

# DHE mode (with PFS)
./run-simulation.sh --use-pfs true
```

### Fleet Size

```bash
# Small: 10 eUICCs
./setup.sh --euicc-count 10

# Medium: 50 eUICCs
./setup.sh --euicc-count 50

# Large: 100+ eUICCs
./setup.sh --euicc-count 100 --hardware-profile A
```

---

## 📈 Metrics and Monitoring

### Prometheus Queries

Access at `http://localhost:9090` after port-forward:

```promql
# CPU usage by service
rate(process_cpu_seconds_total[5m])

# Memory usage
process_resident_memory_bytes

# P95 latency for ES3 handshake
histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[5m]))

# P99 latency for profile download
histogram_quantile(0.99, rate(rsp_es8_duration_seconds_bucket[5m]))

# Successful provisions per second
rate(rsp_activate_total{status="success"}[5m])

# Error rate
rate(rsp_activate_total{status="error"}[5m])

# Per-eUICC metrics (using pod label)
rate(rsp_es3_duration_seconds_sum{pod="euicc-0"}[5m])
```

### Orchestrator Outputs

After each simulation:
- `fleet_results_YYYYMMDD_HHMMSS.json` - Detailed results per eUICC
- `fleet_summary_YYYYMMDD_HHMMSS.csv` - Summary statistics

Retrieve from orchestrator pod:

```bash
POD=$(kubectl get pods -n m2m-rsp-sim -l app=orchestrator --no-headers -o custom-columns=":metadata.name" | head -n1)
kubectl cp m2m-rsp-sim/$POD:/data ./simulation-results/
```

---

## 🎓 Example Scenarios

### Scenario 1: Compare PSK vs DHE Performance

```bash
./setup.sh --euicc-count 30
./run-simulation.sh --iterations 20 --use-pfs false  # PSK
./run-simulation.sh --iterations 20 --use-pfs true   # DHE
# Compare latencies in Prometheus
```

### Scenario 2: Scalability Test

```bash
./setup.sh --euicc-count 10
./run-simulation.sh --iterations 10

kubectl scale statefulset euicc --replicas=50 -n m2m-rsp-sim
./run-simulation.sh --iterations 10

kubectl scale statefulset euicc --replicas=100 -n m2m-rsp-sim
./run-simulation.sh --iterations 10
```

### Scenario 3: Network Impact Analysis

```bash
# Baseline
./setup.sh --network-profile none --euicc-count 20
./run-simulation.sh --iterations 15

# With LTE constraints
./teardown.sh
./setup.sh --network-profile lte --euicc-count 20
./run-simulation.sh --iterations 15
```

See **[EXAMPLES.md](EXAMPLES.md)** for more scenarios!

---

## 🔍 Troubleshooting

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
# Rebuild images
cd k8s/scripts
./build-images.sh

# Verify images exist
docker images | grep m2m-rsp
```

### Orchestrator Can't Discover Pods

```bash
# Check RBAC
kubectl get serviceaccount euicc-orchestrator -n m2m-rsp-sim
kubectl get role pod-reader -n m2m-rsp-sim
kubectl get rolebinding euicc-orchestrator-binding -n m2m-rsp-sim

# Reapply RBAC
kubectl apply -f ../06-orchestrator-rbac.yaml
```

### Out of Resources

```bash
# Check cluster capacity
kubectl top nodes

# Use smaller profile
./teardown.sh
./setup.sh --hardware-profile A --euicc-count 10
```

---

## 📚 Documentation

- **[README.md](README.md)** - Complete reference documentation
- **[QUICKSTART.md](QUICKSTART.md)** - 5-minute getting started guide
- **[EXAMPLES.md](EXAMPLES.md)** - Detailed scenarios and use cases

---

## 🎯 Key Differences: Docker Compose vs Kubernetes

| Aspect | Docker Compose | Kubernetes |
|--------|----------------|------------|
| **eUICC Count** | 1 (k6 bombards it) | 10-1000+ (independent pods) |
| **Realism** | Unrealistic concurrency | One session per eUICC |
| **Scalability** | Limited | Highly scalable |
| **Metrics** | Aggregated only | Per-pod + aggregated |
| **Resource Limits** | Static override file | Dynamic, profile-based |
| **Network Emulation** | Host tc netem | ConfigMap + optional DaemonSet |
| **Orchestration** | k6 load test | Custom Python orchestrator |
| **Use Case** | Development/testing | Performance evaluation |

---

## ✨ What You Can Do Now

1. ✅ **Simulate realistic IoT fleet** (10-1000+ eUICCs)
2. ✅ **Measure per-device metrics** (CPU, memory, latency)
3. ✅ **Test scalability** (find SM-DP/SM-SR bottlenecks)
4. ✅ **Compare crypto variants** (PSK vs DHE performance)
5. ✅ **Analyze network impact** (LTE vs NB-IoT)
6. ✅ **Test hardware profiles** (constrained vs cloud)
7. ✅ **Export comprehensive metrics** (Prometheus + CSV)
8. ✅ **Reproduce research experiments** (consistent, version-controlled)

---

## 🚦 Next Steps

1. **Build images**: `cd k8s/scripts && ./build-images.sh`
2. **Deploy**: `./setup.sh`
3. **Verify**: `./verify-setup.sh`
4. **Run simulation**: `./run-simulation.sh --iterations 10`
5. **Access Prometheus**: `kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim`
6. **View logs**: `kubectl logs -f <pod> -n m2m-rsp-sim`
7. **Scale**: `kubectl scale statefulset euicc --replicas=50 -n m2m-rsp-sim`
8. **Clean up**: `./teardown.sh`

---

## 📝 Notes

- **Requires**: Kubernetes cluster (minikube, kind, or cloud), kubectl, Docker
- **Default config**: 10 eUICCs, profile C, no network emulation, PSK mode
- **All scripts are executable** and ready to use
- **Orchestrator** respects real-world constraint: 1 session per eUICC
- **Prometheus** automatically discovers all pods via Kubernetes SD
- **StatefulSet** provides stable network identities (euicc-0, euicc-1, ...)

---

**Happy simulating! 🚀**

For questions or detailed scenarios, refer to the documentation files in this directory.
