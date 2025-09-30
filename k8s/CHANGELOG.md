# Kubernetes Deployment - Changelog

## Latest Updates (2025-09-30)

### ✅ Enhanced: All-in-One Setup and Complete Teardown

**setup.sh now does everything in one command:**
- ✅ Builds all Docker images (sm-dp, sm-sr, euicc, orchestrator)
- ✅ Auto-detects Kubernetes environment (microk8s/kubectl/minikube/kind)
- ✅ Imports images into Kubernetes automatically
- ✅ Deploys all resources (namespace, configmaps, services, pods)
- ✅ Waits for pods to be ready

**teardown.sh now removes everything:**
- ✅ All Kubernetes resources (pods, services, deployments, namespace)
- ✅ All Docker images (local)
- ✅ All Docker containers with "m2m" in name
- ✅ Images from microk8s/minikube/kind
- ✅ Dangling Docker images

**Before:**
```bash
./build-images.sh    # Step 1: Build images
./setup.sh           # Step 2: Deploy to K8s
# ... use the system ...
./teardown.sh        # Step 3: Remove K8s resources only
# Docker images remain
```

**After:**
```bash
./setup.sh           # One command: build + import + deploy
# ... use the system ...
./teardown.sh        # One command: remove everything
```

## Previous Updates (2025-09-30)

### ✅ Fixed: Image Pull Issues with microk8s

**Problem**: Pods were failing with `ImagePullBackOff` and `ErrImageNeverPull` errors because:
1. Images were built locally but not imported into microk8s
2. Manifests used `imagePullPolicy: IfNotPresent` which tried to pull from Docker Hub
3. Image references didn't include `docker.io/` prefix required by microk8s

**Solution**:
1. Updated all manifests to use `docker.io/m2m-rsp/<service>:latest` image references
2. Changed `imagePullPolicy` to `Never` for local development
3. Enhanced `build-images.sh` to auto-detect and import images into microk8s/minikube/kind

### ✅ Enhanced: Adaptive Kubernetes Environment Detection

**All scripts now automatically detect and adapt to different Kubernetes environments:**

#### `build-images.sh`
- Auto-detects: microk8s, minikube, kind, or generic kubectl
- Automatically imports images after building:
  - **microk8s**: `docker save <image> | microk8s ctr image import -`
  - **minikube**: `minikube image load <image>`
  - **kind**: `kind load docker-image <image>`
- Provides helpful instructions for cloud clusters

#### `setup.sh`
- Detects microk8s and uses `microk8s kubectl` automatically
- Falls back to standard `kubectl` if microk8s not found
- All kubectl commands use `$KUBECTL` variable for consistency

#### `run-simulation.sh`
- Auto-detects Kubernetes environment
- Uses correct kubectl command (`microk8s kubectl` or `kubectl`)
- Updated orchestrator job to use `docker.io/` prefix and `imagePullPolicy: Never`

#### `teardown.sh`
- Adaptive kubectl command detection
- Works with both microk8s and standard kubectl

#### `verify-setup.sh`
- Detects and displays which Kubernetes environment is being used
- Adapts all health check commands accordingly

#### `collect-metrics.sh`
- Auto-detects Kubernetes environment for port-forwarding
- Uses appropriate kubectl command

### 🔧 Technical Changes

**Manifests Updated**:
- `02-sm-dp.yaml`: Image reference changed to `docker.io/m2m-rsp/sm-dp:latest`, `imagePullPolicy: Never`
- `03-sm-sr.yaml`: Image reference changed to `docker.io/m2m-rsp/sm-sr:latest`, `imagePullPolicy: Never`
- `04-euicc.yaml`: Image reference changed to `docker.io/m2m-rsp/euicc:latest`, `imagePullPolicy: Never`
- `07-orchestrator-job.yaml`: Image reference changed to `docker.io/m2m-rsp/orchestrator:latest`, `imagePullPolicy: Never`

**Scripts Enhanced**:
All 6 scripts now include:
```bash
# Detect Kubernetes environment
KUBECTL="kubectl"
if command -v microk8s &> /dev/null && microk8s status &> /dev/null; then
    KUBECTL="microk8s kubectl"
fi
```

### 📝 Usage Examples

#### For microk8s Users:
```bash
# Build and auto-import images
cd k8s/scripts
./build-images.sh  # Automatically detects microk8s and imports images

# Deploy (automatically uses 'microk8s kubectl')
./setup.sh --euicc-count 10

# Run simulation
./run-simulation.sh --iterations 10

# Teardown
./teardown.sh
```

#### For Standard kubectl Users:
```bash
# Same commands work automatically
cd k8s/scripts
./build-images.sh  # Detects kubectl environment
./setup.sh
./run-simulation.sh --iterations 10
```

#### For minikube Users:
```bash
# Build and auto-load to minikube
cd k8s/scripts
./build-images.sh  # Automatically loads images to minikube

# Rest is the same
./setup.sh
./run-simulation.sh --iterations 10
```

### 🎯 Benefits

1. **Zero Configuration**: Scripts automatically detect your Kubernetes environment
2. **Works Everywhere**: microk8s, minikube, kind, or standard kubectl
3. **No Manual Steps**: Images are automatically imported/loaded after building
4. **Consistent Experience**: Same commands work across all environments
5. **Better Error Messages**: Clear feedback about which environment is detected

### 🐛 Bug Fixes

- Fixed: `ImagePullBackOff` errors on microk8s
- Fixed: `ErrImageNeverPull` errors due to missing images
- Fixed: Image reference format for microk8s compatibility
- Fixed: Scripts assuming standard kubectl when microk8s is installed

### 📚 Documentation

All documentation files remain accurate. The adaptive behavior is transparent to users - the same commands work regardless of Kubernetes environment.

---

## Initial Release

### Features
- Complete Kubernetes deployment for M2M RSP simulation
- 1 SM-DP + 1 SM-SR + N eUICCs architecture
- Python fleet orchestrator for realistic provisioning
- Hardware profiles (A, B, C, D) via Kustomize
- Network emulation support (none, lte, nb-iot)
- Prometheus metrics collection
- Comprehensive documentation

### Files Created
- 8 Kubernetes manifests
- 3 orchestrator files (Python + Dockerfile)
- 6 shell scripts
- 3 hardware profile overlays
- 5 documentation files

Total: 26 files
