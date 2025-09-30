# M2M RSP Kubernetes Deployment

This directory contains Kubernetes manifests and scripts for deploying a realistic M2M Remote SIM Provisioning simulation at scale.

## Architecture

```
┌─────────────┐
│   SM-DP     │ ← 1 instance (central data preparation)
│  (Port 8001)│
└──────┬──────┘
       │
┌──────┴──────┐
│   SM-SR     │ ← 1 instance (central routing)
│  (Port 8002)│
└──────┬──────┘
       │
       ├─────────┬─────────┬─────────┐
       │         │         │         │
  ┌────▼───┐ ┌──▼────┐ ┌──▼────┐ ┌──▼────┐
  │ eUICC-0│ │eUICC-1│ │eUICC-2│ │eUICC-N│ ← N instances (IoT devices)
  │  :8003 │ │ :8003 │ │ :8003 │ │ :8003 │
  └────────┘ └───────┘ └───────┘ └───────┘
```

## Key Differences from Docker Compose

- **Realistic scaling**: Deploy 1 SM-DP + 1 SM-SR + N eUICCs (10-1000+)
- **One session per eUICC**: Each eUICC handles ONE provisioning at a time
- **Per-entity metrics**: Individual pod-level CPU, memory, and latency tracking
- **Hardware profiles**: A (constrained), B (gateway), C (edge), D (cloud)
- **Network emulation**: tc netem profiles (nb-iot, lte) via DaemonSet

## Prerequisites

- Kubernetes cluster (minikube, kind, or cloud provider)
- kubectl configured
- Docker for building images

## Quick Start

### 1. Build Images

```bash
cd k8s/scripts
./build-images.sh --tag latest
```

If using a registry:
```bash
./build-images.sh --registry docker.io/myuser --tag v1.0.0
docker push docker.io/myuser/sm-dp:v1.0.0
docker push docker.io/myuser/sm-sr:v1.0.0
docker push docker.io/myuser/euicc:v1.0.0
docker push docker.io/myuser/orchestrator:v1.0.0
```

### 2. Deploy Infrastructure

```bash
# Deploy with 50 eUICCs, hardware profile B, LTE network
./setup.sh --euicc-count 50 --hardware-profile B --network-profile lte

# Or use defaults (10 eUICCs, profile C, no network emulation)
./setup.sh
```

### 3. Run Simulation

```bash
# Run 10 provisioning iterations with PSK mode
./run-simulation.sh --iterations 10 --use-pfs false

# Run 5 iterations with PFS (DHE) mode
./run-simulation.sh --iterations 5 --use-pfs true
```

### 4. Collect Metrics

```bash
# Collect Prometheus metrics
./collect-metrics.sh --output ../../data/k8s-metrics

# Or access Prometheus UI
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim
# Visit http://localhost:9090
```

### 5. Teardown

```bash
./teardown.sh
```

## Directory Structure

```
k8s/
├── 00-namespace.yaml           # Namespace definition
├── 01-configmap.yaml           # Configuration (PSK, PFS, network profile)
├── 02-sm-dp.yaml               # SM-DP Deployment + Service
├── 03-sm-sr.yaml               # SM-SR Deployment + Service
├── 04-euicc.yaml               # eUICC StatefulSet + Headless Service
├── 05-prometheus.yaml          # Prometheus Deployment + ConfigMap + RBAC
├── 06-orchestrator-rbac.yaml   # RBAC for orchestrator
├── 07-orchestrator-job.yaml    # Orchestrator Job template
├── orchestrator/
│   ├── fleet_orchestrator.py   # Python orchestrator for fleet simulation
│   ├── Dockerfile              # Orchestrator container image
│   └── requirements.txt        # Python dependencies
├── overlays/
│   ├── profile-a/              # Hardware profile A (constrained IoT)
│   ├── profile-b/              # Hardware profile B (embedded gateway)
│   └── profile-d/              # Hardware profile D (cloud)
└── scripts/
    ├── setup.sh                # Deploy all resources
    ├── teardown.sh             # Remove all resources
    ├── run-simulation.sh       # Run fleet simulation
    ├── collect-metrics.sh      # Export Prometheus metrics
    └── build-images.sh         # Build Docker images
```

## Hardware Profiles

Configure resource limits to simulate different deployment scenarios:

| Profile | SM-DP        | SM-SR        | eUICC        | Use Case           |
|---------|--------------|--------------|--------------|---------------------|
| **A**   | 0.1 CPU, 128M | 0.1 CPU, 128M | 0.05 CPU, 64M | Constrained IoT (very limited) |
| **B**   | 1 CPU, 1G    | 0.5 CPU, 512M | 0.5 CPU, 512M | Embedded Gateway   |
| **C**   | 2 CPU, 4G    | 2 CPU, 2G    | 1 CPU, 1G    | Edge Server (default) |
| **D**   | 4 CPU, 8G    | 4 CPU, 4G    | 2 CPU, 2G    | Cloud Deployment   |

**Note**: All profiles use single uvicorn worker for fair comparison of resource constraints (stateful session management requires shared state across workers).

**Important**: Profile A is intentionally resource-constrained to simulate real IoT device limitations. Under load, it will exhibit:
- Higher CPU throttling and memory pressure
- More frequent timeouts and connection errors
- Slower response times compared to profiles C/D
- Resource exhaustion under parallel load

This is realistic behavior for embedded devices with minimal compute resources.

Apply with:
```bash
./setup.sh --hardware-profile A
# Or use kustomize directly
kubectl apply -k overlays/profile-a/
```

## Network Emulation Profiles

Configure network conditions to simulate IoT connectivity:

| Profile   | Latency      | Jitter  | Loss | Bandwidth |
|-----------|--------------|---------|------|-----------|
| **none**  | -            | -       | -    | No limit  |
| **nb-iot**| 250ms        | ±50ms   | 1%   | 50 kbit/s |
| **lte**   | 100ms        | ±20ms   | 0.5% | 1 mbit/s  |

**Note**: Network emulation requires privileged DaemonSet with tc netem. Set via:
```bash
./setup.sh --network-profile lte
```

## Orchestrator Behavior

The **fleet_orchestrator.py** script implements realistic provisioning:

1. Discovers all eUICC pods via Kubernetes API
2. For each iteration:
   - Provisions ONE profile per eUICC **in parallel**
   - Waits for all eUICCs to complete before next iteration
3. Each eUICC runs: ES3 → ES8 → Activate (sequential)
4. Exports results to JSON and CSV with per-phase timings

This differs from k6 which bombards a single eUICC with concurrent requests.

## Monitoring

### Prometheus Metrics

Each service exposes `/metrics` endpoint with:
- `rsp_<phase>_duration_seconds` - Latency histograms (es3, es5, es8, activate)
- `rsp_<phase>_total` - Request counters with status labels
- `process_cpu_seconds_total` - CPU usage
- `process_resident_memory_bytes` - Memory usage

### Access Prometheus UI

```bash
kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim
```

Visit http://localhost:9090 and run queries:
```promql
# P95 latency for ES3 across all eUICCs
histogram_quantile(0.95, rate(rsp_es3_duration_seconds_bucket[5m]))

# CPU usage by pod
rate(process_cpu_seconds_total[5m])

# Successful provisions per second
rate(rsp_activate_total{status="success"}[5m])
```

## Scaling

### Scale eUICC Fleet

```bash
# Scale to 100 eUICCs
kubectl scale statefulset euicc --replicas=100 -n m2m-rsp-sim

# Check status
kubectl get pods -n m2m-rsp-sim -l app=euicc
```

### Scale Central Services (if needed)

```bash
# Scale SM-SR to 2 replicas (load balancing)
kubectl scale deployment sm-sr --replicas=2 -n m2m-rsp-sim
```

## Troubleshooting

### Pods not starting
```bash
kubectl describe pod -n m2m-rsp-sim
kubectl logs -l app=sm-dp -n m2m-rsp-sim
```

### Orchestrator fails to discover pods
```bash
# Check RBAC permissions
kubectl auth can-i list pods --namespace=m2m-rsp-sim --as=system:serviceaccount:m2m-rsp-sim:euicc-orchestrator

# View orchestrator logs
kubectl logs -l app=orchestrator -n m2m-rsp-sim
```

### High resource usage
```bash
# Check resource consumption
kubectl top pods -n m2m-rsp-sim

# Apply more restrictive hardware profile
./setup.sh --hardware-profile A --euicc-count 10
```

## Advanced Usage

### Custom ConfigMap

```bash
kubectl patch configmap m2m-rsp-config -n m2m-rsp-sim \
  --type merge \
  -p '{"data":{"RSP_USE_PFS_DEFAULT":"true","RSP_PROFILE_SIZE":"2048"}}'

# Restart pods to pick up changes
kubectl rollout restart deployment/sm-dp -n m2m-rsp-sim
kubectl rollout restart statefulset/euicc -n m2m-rsp-sim
```

### Run Orchestrator Locally

```bash
cd orchestrator
pip install -r requirements.txt
python3 fleet_orchestrator.py \
  --namespace m2m-rsp-sim \
  --iterations 5 \
  --use-pfs false \
  --output /tmp/results
```

### Export Results from Job

```bash
POD=$(kubectl get pods -n m2m-rsp-sim -l app=orchestrator -o name | head -n1)
kubectl cp m2m-rsp-sim/${POD#*/}:/data ./simulation-results/
```

## Performance Expectations

On a typical Kubernetes cluster:

- **10 eUICCs**: ~30-60s per iteration (profile C, no network emulation)
- **100 eUICCs**: ~30-90s per iteration (depends on cluster resources)
- **1000 eUICCs**: Requires substantial cluster (recommend profile A, staged deployment)

Network emulation adds:
- **LTE**: +200ms per request
- **NB-IoT**: +500ms per request

## Best Practices

1. **Start small**: Test with 10 eUICCs before scaling to 100+
2. **Monitor resources**: Use `kubectl top` and Prometheus
3. **Choose appropriate profile**: Match hardware profile to cluster capacity
4. **Staged deployment**: For 100+ eUICCs, scale gradually
5. **Network emulation**: Apply only when needed (requires privileged pods)
6. **Clean up**: Run `./teardown.sh` after experiments

## References

- Main repository: `../README.md`
- Docker Compose version: `../docker-compose.yml`
- Original test runner: `../scripts/test_runner.sh`

---

For questions or issues, refer to the main repository README or create an issue.
