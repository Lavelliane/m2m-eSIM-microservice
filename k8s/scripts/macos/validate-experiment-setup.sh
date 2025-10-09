#!/usr/bin/env bash
#
# validate-experiment-setup.sh
# ----------------------------
# Validate that everything is ready for the automated experiment
#
# Usage:
#   ./validate-experiment-setup.sh

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)

echo "=========================================="
echo "M2M RSP Experiment Setup Validation"
echo "=========================================="
echo ""

ISSUES=0

# Check Docker
echo "[1/8] Checking Docker..."
if docker info &> /dev/null; then
    echo "  ✓ Docker is running"
else
    echo "  ✗ Docker is not running"
    echo "    Action: Start Docker Desktop"
    ISSUES=$((ISSUES + 1))
fi

# Check kubectl
echo ""
echo "[2/8] Checking kubectl..."
if command -v kubectl &> /dev/null; then
    echo "  ✓ kubectl found"
else
    echo "  ✗ kubectl not found"
    echo "    Action: brew install kubectl"
    ISSUES=$((ISSUES + 1))
fi

# Check Kubernetes
echo ""
echo "[3/8] Checking Kubernetes..."
if kubectl cluster-info &> /dev/null; then
    CONTEXT=$(kubectl config current-context)
    echo "  ✓ Kubernetes is available"
    echo "    Context: $CONTEXT"
else
    echo "  ✗ Kubernetes is not available"
    echo "    Action: Enable Kubernetes in Docker Desktop"
    ISSUES=$((ISSUES + 1))
fi

# Check Python 3
echo ""
echo "[4/8] Checking Python..."
if command -v python3 &> /dev/null; then
    PYTHON_VER=$(python3 --version)
    echo "  ✓ $PYTHON_VER"
else
    echo "  ✗ Python 3 not found"
    echo "    Action: brew install python3"
    ISSUES=$((ISSUES + 1))
fi

# Check jq (optional but recommended)
echo ""
echo "[5/8] Checking jq (optional)..."
if command -v jq &> /dev/null; then
    echo "  ✓ jq found"
else
    echo "  ⚠ jq not found (optional, but recommended)"
    echo "    Action: brew install jq"
fi

# Check required scripts
echo ""
echo "[6/8] Checking experiment scripts..."
REQUIRED_SCRIPTS=(
    "setup-experiment.sh"
    "run-full-experiment.sh"
    "analyze-experiment.py"
    "setup-macos.sh"
    "run-simulation-macos.sh"
    "teardown-macos.sh"
    "collect-metrics-macos.sh"
)

for script in "${REQUIRED_SCRIPTS[@]}"; do
    if [ -f "$SCRIPT_DIR/$script" ] && [ -x "$SCRIPT_DIR/$script" ]; then
        echo "  ✓ $script"
    else
        echo "  ✗ $script (missing or not executable)"
        ISSUES=$((ISSUES + 1))
    fi
done

# Check Docker images (should be built)
echo ""
echo "[7/8] Checking Docker images..."
REQUIRED_IMAGES=(
    "docker.io/m2m-rsp/sm-dp:latest"
    "docker.io/m2m-rsp/sm-sr:latest"
    "docker.io/m2m-rsp/euicc:latest"
    "docker.io/m2m-rsp/orchestrator:latest"
)

IMAGES_FOUND=0
for image in "${REQUIRED_IMAGES[@]}"; do
    if docker images --format "{{.Repository}}:{{.Tag}}" | grep -q "$image"; then
        echo "  ✓ $image"
        IMAGES_FOUND=$((IMAGES_FOUND + 1))
    else
        echo "  ⚠ $image (not built yet)"
    fi
done

if [ $IMAGES_FOUND -eq 0 ]; then
    echo ""
    echo "  ⚠ No Docker images found - need to build before experiment"
    echo "    Action: ./build-images-macos.sh"
fi

# Check Python venv
echo ""
echo "[8/8] Checking Python virtual environment..."
if [ -d "$SCRIPT_DIR/venv" ]; then
    echo "  ✓ Virtual environment exists"
    
    # Check if packages are installed
    if [ -f "$SCRIPT_DIR/venv/bin/python" ]; then
        if "$SCRIPT_DIR/venv/bin/python" -c "import pandas, matplotlib, seaborn, numpy" 2>/dev/null; then
            echo "  ✓ Required packages installed"
        else
            echo "  ⚠ Some packages missing"
            echo "    Action: ./setup-experiment.sh"
        fi
    fi
else
    echo "  ⚠ Virtual environment not created"
    echo "    Action: ./setup-experiment.sh"
fi

# Summary
echo ""
echo "=========================================="
echo "Validation Summary"
echo "=========================================="
echo ""

if [ $ISSUES -eq 0 ]; then
    echo "✅ All critical checks passed!"
    echo ""
    echo "Ready to run experiment:"
    echo ""
    if [ $IMAGES_FOUND -eq 0 ]; then
        echo "  1. Build Docker images:"
        echo "     ./build-images-macos.sh"
        echo ""
    fi
    if [ ! -d "$SCRIPT_DIR/venv" ]; then
        echo "  2. Setup Python environment:"
        echo "     ./setup-experiment.sh"
        echo ""
    fi
    echo "  3. Run experiment:"
    echo "     ./run-full-experiment.sh"
    echo ""
else
    echo "❌ Found $ISSUES critical issue(s)"
    echo ""
    echo "Please fix the issues above before running the experiment."
    echo ""
    exit 1
fi


