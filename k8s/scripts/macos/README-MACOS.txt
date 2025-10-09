===============================================================================
M2M RSP Simulation - macOS Scripts
===============================================================================

This directory contains macOS-optimized scripts for running the M2M RSP
simulation on macOS with Docker Desktop, minikube, or kind.

DIFFERENCES FROM MAIN SCRIPTS:
===============================================================================
- Removed microk8s-specific logic (microk8s doesn't run natively on macOS)
- Optimized for Docker Desktop for Mac (default Kubernetes on macOS)
- Added support for minikube and kind (common macOS alternatives)
- Better error handling for macOS environments
- Improved Docker image handling for macOS

PREREQUISITES:
===============================================================================
1. Docker Desktop for Mac (with Kubernetes enabled)
   OR minikube (brew install minikube)
   OR kind (brew install kind)

2. kubectl (brew install kubectl or via Docker Desktop)

3. Recommended: jq for JSON parsing (brew install jq)

SCRIPTS:
===============================================================================

1. setup-macos.sh
   Deploy the M2M RSP simulation to Kubernetes on macOS
   
   Usage:
     ./setup-macos.sh --euicc-count 10 --hardware-profile C
   
   Hardware Profiles (see PERFORMANCE_TUNING.md for details):
     A - Constrained IoT (50-100m CPU, 64-128Mi RAM, 1 worker)
     B - Embedded Gateway (0.5-1 CPU, 512Mi-1Gi RAM, 1 worker)
     C - Edge Server (1-2 CPU, 1-4Gi RAM, 1 worker)
     D - Cloud (2-4 CPU, 2-8Gi RAM, 1 worker)

2. run-simulation-macos.sh
   Run a fleet provisioning simulation
   
   Usage:
     ./run-simulation-macos.sh --iterations 10 --use-pfs false
   
   Results saved to: /tmp/m2m-rsp-results/

3. teardown-macos.sh
   Remove all simulation resources from Kubernetes and Docker
   
   Usage:
     ./teardown-macos.sh
   
   Removes:
     - Kubernetes resources (namespace, pods, services)
     - Docker images and containers
     - Docker volumes and networks
     - Cached images (minikube/kind)

4. build-images-macos.sh
   Build Docker images and load them into Kubernetes
   
   Usage:
     ./build-images-macos.sh
   
   Auto-detects Docker Desktop, minikube, or kind

5. verify-setup-macos.sh
   Check health and status of the deployed simulation
   
   Usage:
     ./verify-setup-macos.sh

6. collect-metrics-macos.sh
   Collect Prometheus metrics and export to files
   
   Usage:
     ./collect-metrics-macos.sh --output ./metrics/

QUICK START:
===============================================================================

1. Ensure Docker Desktop is running with Kubernetes enabled
   (or start minikube/kind)

2. Deploy with default settings:
   ./setup-macos.sh

3. Verify deployment:
   ./verify-setup-macos.sh

4. Run simulation:
   ./run-simulation-macos.sh --iterations 10

5. View results:
   cat /tmp/m2m-rsp-results/*.csv
   cat /tmp/m2m-rsp-results/*.json | jq .

6. Clean up:
   ./teardown-macos.sh

PERFORMANCE TUNING:
===============================================================================
All performance tuning features from PERFORMANCE_TUNING.md are supported:

- Hardware profiles (A/B/C/D) with realistic resource constraints
- Worker count configuration (single worker for fair comparison)
- Reduced timeouts for faster failure detection
- Kubernetes resource enforcement (CPU throttling, memory limits)

Example with Profile A (Constrained IoT):
  ./setup-macos.sh --euicc-count 20 --hardware-profile A
  ./run-simulation-macos.sh --iterations 10

This will demonstrate realistic performance differences between profiles.

KUBERNETES ENVIRONMENTS:
===============================================================================

Docker Desktop for Mac:
  - Default and recommended for macOS
  - Images built locally are automatically available
  - No additional import steps needed
  - Results accessible at /tmp/m2m-rsp-results/

minikube:
  - Requires image loading: minikube image load <image>
  - Scripts handle this automatically
  - Results stored in minikube VM at /tmp/m2m-rsp-results/
  - Access via: minikube ssh 'cat /tmp/m2m-rsp-results/*.csv'

kind:
  - Requires image loading: kind load docker-image <image>
  - Scripts handle this automatically
  - Results accessible via kubectl logs

MONITORING:
===============================================================================

View Prometheus metrics:
  kubectl port-forward svc/prometheus 9090:9090 -n m2m-rsp-sim
  Open: http://localhost:9090

Monitor pod resources:
  kubectl top pods -n m2m-rsp-sim

Watch pod status:
  kubectl get pods -n m2m-rsp-sim -w

View logs:
  kubectl logs -l app=sm-dp -n m2m-rsp-sim -f

TROUBLESHOOTING:
===============================================================================

Issue: "kubectl not found"
Solution: brew install kubectl or enable Kubernetes in Docker Desktop

Issue: "Docker is not running"
Solution: Start Docker Desktop application

Issue: "No Kubernetes environment found"
Solution: Enable Kubernetes in Docker Desktop preferences
         OR: brew install minikube && minikube start

Issue: Pods stuck in "Pending" state
Solution: Check Docker Desktop resource limits (increase CPU/Memory)
         Settings > Resources > Increase CPU/Memory allocations

Issue: Images not found
Solution: Run ./build-images-macos.sh to rebuild and import images

Issue: Port already in use (9090, 8001, etc.)
Solution: Kill existing port-forward: lsof -ti:9090 | xargs kill

FOR MORE INFORMATION:
===============================================================================
See parent directory documentation:
  - ../../../README.md              - Main project README
  - ../../PERFORMANCE_TUNING.md     - Performance tuning guide
  - ../../SETUP_GUIDE.md            - Detailed setup instructions
  - ../../METRICS_GUIDE.md          - Metrics and monitoring guide

Last Updated: 2025-10-08
Compatible with: macOS (Intel and Apple Silicon)

