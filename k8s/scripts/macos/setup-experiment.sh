#!/usr/bin/env bash
#
# setup-experiment.sh
# -------------------
# Set up Python virtual environment for M2M RSP experiment analysis
#
# Usage:
#   ./setup-experiment.sh

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
VENV_DIR="$SCRIPT_DIR/venv"

echo "=========================================="
echo "M2M RSP Experiment - Python Setup"
echo "=========================================="
echo ""

# Check if Python 3 is available
if ! command -v python3 &> /dev/null; then
    echo "ERROR: python3 not found."
    echo "Install: brew install python3"
    exit 1
fi

PYTHON_VERSION=$(python3 --version)
echo "✓ Found: $PYTHON_VERSION"

# Create virtual environment
if [ -d "$VENV_DIR" ]; then
    echo ""
    read -p "Virtual environment already exists. Recreate? (y/N) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        echo "Removing existing venv..."
        rm -rf "$VENV_DIR"
    else
        echo "Using existing venv."
        source "$VENV_DIR/bin/activate"
        echo "✓ Virtual environment activated"
        exit 0
    fi
fi

echo ""
echo "Creating virtual environment..."
python3 -m venv "$VENV_DIR"
echo "✓ Virtual environment created at: $VENV_DIR"

# Activate virtual environment
source "$VENV_DIR/bin/activate"
echo "✓ Virtual environment activated"

# Upgrade pip
echo ""
echo "Upgrading pip..."
pip install --upgrade pip --quiet
echo "✓ pip upgraded"

# Install dependencies
echo ""
echo "Installing analysis dependencies..."
echo "  - pandas (data manipulation)"
echo "  - matplotlib (plotting)"
echo "  - seaborn (statistical visualization)"
echo "  - numpy (numerical computing)"
echo ""

pip install -r "$SCRIPT_DIR/requirements-analysis.txt" --quiet

echo "✓ Dependencies installed"

# Verify installations
echo ""
echo "Verifying installations..."
python3 -c "import pandas; print(f'  ✓ pandas {pandas.__version__}')"
python3 -c "import matplotlib; print(f'  ✓ matplotlib {matplotlib.__version__}')"
python3 -c "import seaborn; print(f'  ✓ seaborn {seaborn.__version__}')"
python3 -c "import numpy; print(f'  ✓ numpy {numpy.__version__}')"

echo ""
echo "=========================================="
echo "Setup complete!"
echo "=========================================="
echo ""
echo "To activate the virtual environment:"
echo "  source $VENV_DIR/bin/activate"
echo ""
echo "To run the full experiment:"
echo "  ./run-full-experiment.sh"
echo ""
echo "To analyze results:"
echo "  source venv/bin/activate"
echo "  python analyze-experiment.py --experiment-id <ID>"
echo ""


