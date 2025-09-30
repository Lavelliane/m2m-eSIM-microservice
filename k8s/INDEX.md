# Kubernetes Deployment - Complete Index

## 📋 Overview

This directory contains a **production-grade Kubernetes deployment** for the M2M RSP simulation, enabling realistic IoT fleet testing at scale.

---

## 🚀 Start Here

| Document | Purpose | When to Use |
|----------|---------|-------------|
| **[QUICKSTART.md](QUICKSTART.md)** | Get running in 5 minutes | First time setup |
| **[DEPLOYMENT_SUMMARY.md](DEPLOYMENT_SUMMARY.md)** | Implementation details | Understand what was built |
| **[README.md](README.md)** | Complete reference | Detailed documentation |
| **[EXAMPLES.md](EXAMPLES.md)** | Use case scenarios | Learn by example |

---

## 📁 File Inventory

### Kubernetes Manifests (8 files)

| File | Purpose | Key Configuration |
|------|---------|-------------------|
| `00-namespace.yaml` | Creates `m2m-rsp-sim` namespace | Isolated environment |
| `01-configmap.yaml` | Configuration parameters | PSK, PFS, network profile |
| `02-sm-dp.yaml` | SM-DP Deployment + Service | 1 replica, port 8001 |
| `03-sm-sr.yaml` | SM-SR Deployment + Service | 1 replica, port 8002 |
| `04-euicc.yaml` | eUICC StatefulSet + Service | N replicas (default 10) |
| `05-prometheus.yaml` | Prometheus + ConfigMap + RBAC | Metrics collection |
| `06-orchestrator-rbac.yaml` | RBAC for pod discovery | ServiceAccount + Role |
| `07-orchestrator-job.yaml` | Orchestrator Job template | Fleet simulation runner |

### Orchestrator (3 files)

| File | Purpose |
|------|---------|
| `orchestrator/fleet_orchestrator.py` | Python script for realistic fleet simulation |
| `orchestrator/Dockerfile` | Container image for orchestrator |
| `orchestrator/requirements.txt` | Python dependencies (kubernetes, aiohttp) |

### Scripts (6 files)

| Script | Purpose | Usage |
|--------|---------|-------|
| `scripts/setup.sh` | Deploy infrastructure | `./setup.sh --euicc-count 50` |
| `scripts/teardown.sh` | Remove all resources | `./teardown.sh` |
| `scripts/run-simulation.sh` | Run fleet simulation | `./run-simulation.sh --iterations 10` |
| `scripts/verify-setup.sh` | Health check | `./verify-setup.sh` |
| `scripts/build-images.sh` | Build Docker images | `./build-images.sh --tag latest` |
| `scripts/collect-metrics.sh` | Export Prometheus data | `./collect-metrics.sh` |

### Hardware Profile Overlays (3 directories)

| Profile | Resources | Use Case |
|---------|-----------|----------|
| `overlays/profile-a/` | 0.1-0.2 CPU, 128-256M RAM | Constrained IoT |
| `overlays/profile-b/` | 0.5-1 CPU, 512M-1G RAM | Embedded Gateway |
| `overlays/profile-d/` | 2-4 CPU, 2-8G RAM | Cloud Deployment |

### Documentation (5 files)

| Document | Contents |
|----------|----------|
| `README.md` | Complete reference documentation |
| `QUICKSTART.md` | 5-minute getting started guide |
| `EXAMPLES.md` | Detailed scenarios and use cases |
| `DEPLOYMENT_SUMMARY.md` | Implementation summary |
| `INDEX.md` | This file |

---

## 🎯 Common Tasks

### First Time Setup

```bash
cd k8s/scripts
./build-images.sh              # Build Docker images
./setup.sh                     # Deploy with defaults
./verify-setup.sh              # Check health
./run-simulation.sh            # Run first test
```

### Scale Fleet

```bash
kubectl scale statefulset euicc --replicas=50 -n m2m-rsp-sim
./run-simulation.sh --iterations 10
```

### Change Hardware Profile

```bash
./teardown.sh
./setup.sh --hardware-profile A --euicc-count 30
```

### Access Prometheus

```bash
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim
# Visit http://localhost:9090
```

### View Logs

```bash
kubectl logs -f -l app=sm-dp -n m2m-rsp-sim
kubectl logs -f -l app=euicc -n m2m-rsp-sim
```

### Export Results

```bash
POD=$(kubectl get pods -n m2m-rsp-sim -l app=orchestrator --no-headers -o custom-columns=":metadata.name" | head -n1)
kubectl cp m2m-rsp-sim/$POD:/data ./results/
```

### Clean Up

```bash
./teardown.sh
```

---

## 🏗️ Architecture Summary

```
┌─────────────────────────────────────────────────────┐
│              Kubernetes Cluster                      │
│  ┌──────────────────────────────────────────────┐  │
│  │      Namespace: m2m-rsp-sim                   │  │
│  │                                                │  │
│  │  ┌──────────┐  ┌──────────┐  ┌───────────┐  │  │
│  │  │  SM-DP   │  │  SM-SR   │  │Prometheus │  │  │
│  │  │(Deploy)  │◄─┤(Deploy)  │  │ (Deploy)  │  │  │
│  │  └────┬─────┘  └────┬─────┘  └─────┬─────┘  │  │
│  │       │             │                │        │  │
│  │       └─────────────┴────────────────┘        │  │
│  │                     │                          │  │
│  │       ┌─────────────┴─────────────┐           │  │
│  │       │                           │           │  │
│  │  ┌────▼────┐  ┌────▼────┐  ┌────▼────┐      │  │
│  │  │ eUICC-0 │  │ eUICC-1 │  │ eUICC-N │      │  │
│  │  │  (Pod)  │  │  (Pod)  │..│  (Pod)  │      │  │
│  │  └─────────┘  └─────────┘  └─────────┘      │  │
│  │       │                           │           │  │
│  │       └──────────┬────────────────┘           │  │
│  │                  │                             │  │
│  │         ┌────────▼────────┐                   │  │
│  │         │  Orchestrator   │                   │  │
│  │         │      (Job)      │                   │  │
│  │         └─────────────────┘                   │  │
│  └──────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────┘
```

---

## 📊 Key Metrics

### Per-Pod Metrics (via Prometheus)

- **CPU**: `rate(process_cpu_seconds_total[5m])`
- **Memory**: `process_resident_memory_bytes`
- **Latency**: `histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[5m]))`
- **Throughput**: `rate(rsp_activate_total{status="success"}[5m])`

### Orchestrator Output

- `fleet_results_TIMESTAMP.json` - Detailed per-eUICC results
- `fleet_summary_TIMESTAMP.csv` - Summary statistics

---

## 🔧 Configuration

### ConfigMap Variables

```yaml
RSP_PSK: "hex-encoded-key"
RSP_USE_PFS_DEFAULT: "false"  # or "true"
RSP_PROFILE_SIZE: "1024"
NETWORK_PROFILE: "none"       # or "nb-iot", "lte"
```

### Hardware Profiles (Kustomize Overlays)

- **A**: Constrained IoT (0.1-0.2 CPU, 128-256M)
- **B**: Embedded Gateway (0.5-1 CPU, 512M-1G)
- **C**: Edge Server (1-2 CPU, 1-4G) - **DEFAULT**
- **D**: Cloud (2-4 CPU, 2-8G)

### Network Profiles

- **none**: No emulation
- **lte**: 100ms±20ms, 0.5% loss, 1 Mbit/s
- **nb-iot**: 250ms±50ms, 1% loss, 50 Kbit/s

---

## 💡 Design Decisions

### Why Kubernetes?

1. **Realistic scaling**: Deploy 10-1000+ independent eUICCs
2. **Per-entity metrics**: Track each eUICC individually
3. **Dynamic scaling**: `kubectl scale` to adjust fleet size
4. **Resource constraints**: K8s native CPU/memory limits
5. **Service discovery**: Prometheus auto-discovers pods

### Why StatefulSet for eUICC?

- Stable network identities (euicc-0, euicc-1, ...)
- Ordered scaling and rolling updates
- Per-pod persistent identity for metrics

### Why Custom Orchestrator?

- Respects constraint: **1 session per eUICC** at a time
- Realistic concurrency patterns (unlike k6)
- Kubernetes-native (discovers pods via API)
- Exports detailed per-device results

---

## 🎓 Learning Resources

### Scenario-Based Learning

1. **[QUICKSTART.md](QUICKSTART.md)** - Follow step-by-step guide
2. **[EXAMPLES.md](EXAMPLES.md)** - Study concrete scenarios:
   - PSK vs DHE performance comparison
   - Scalability testing (10 → 100 eUICCs)
   - Network condition analysis
   - Hardware profile comparison

### Documentation Deep Dive

1. **[README.md](README.md)** - Architecture, configuration, troubleshooting
2. **[DEPLOYMENT_SUMMARY.md](DEPLOYMENT_SUMMARY.md)** - Implementation details

---

## 🆚 Docker Compose vs Kubernetes

| Feature | Docker Compose | Kubernetes |
|---------|----------------|------------|
| **eUICC Count** | 1 | 10-1000+ |
| **Realism** | k6 bombards single eUICC | 1 session per eUICC |
| **Scalability** | Not scalable | Highly scalable |
| **Metrics** | Aggregated | Per-pod + aggregated |
| **Setup Time** | 1 minute | 5 minutes |
| **Best For** | Development | Performance evaluation |

---

## ✅ Checklist

Before running your first simulation:

- [ ] Kubernetes cluster running
- [ ] kubectl configured
- [ ] Docker installed
- [ ] Images built (`./build-images.sh`)
- [ ] Infrastructure deployed (`./setup.sh`)
- [ ] Pods are ready (`./verify-setup.sh`)

Ready to simulate:

- [ ] Run simulation (`./run-simulation.sh`)
- [ ] Access Prometheus (`kubectl port-forward svc/prometheus 9090:9090`)
- [ ] Export results (copy from orchestrator pod)
- [ ] Clean up when done (`./teardown.sh`)

---

## 🔗 Quick Links

**Setup**
- [Build Images](scripts/build-images.sh)
- [Deploy](scripts/setup.sh)
- [Verify](scripts/verify-setup.sh)

**Run**
- [Simulate](scripts/run-simulation.sh)
- [Collect Metrics](scripts/collect-metrics.sh)

**Cleanup**
- [Teardown](scripts/teardown.sh)

**Documentation**
- [Quick Start](QUICKSTART.md)
- [Full README](README.md)
- [Examples](EXAMPLES.md)
- [Summary](DEPLOYMENT_SUMMARY.md)

---

## 📞 Support

For issues or questions:
1. Check [README.md](README.md) troubleshooting section
2. Run `./verify-setup.sh` to diagnose problems
3. View pod logs: `kubectl logs <pod> -n m2m-rsp-sim`
4. Check pod status: `kubectl describe pod <pod> -n m2m-rsp-sim`

---

**Happy simulating! 🚀**
