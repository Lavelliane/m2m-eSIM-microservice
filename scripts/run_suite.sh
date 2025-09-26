#!/usr/bin/env bash
set -eo pipefail

# run_suite.sh
# -------------
#
# Convenience script to execute a suite of performance experiments for
# the M2M RSP testbed.  It iterates over a set of cryptographic
# variants and network profiles, spins up the Docker Compose stack,
# executes the k6 workload and collects Prometheus metrics.  The
# results are stored in the ``data/`` directory as JSON and CSV.

DIR=$(cd "$(dirname "$0")/.." && pwd)
DATA_DIR="$DIR/data"
mkdir -p "$DATA_DIR"

# Default experiment parameters
VARIANTS=(psk dhe)
PROFILES=(none nb-iot lte)
VUS=10
DURATION="1m"

while (( "$#" )); do
  case "$1" in
    --variants)
      IFS=',' read -r -a VARIANTS <<< "$2"
      shift 2;;
    --profiles)
      IFS=',' read -r -a PROFILES <<< "$2"
      shift 2;;
    --vus)
      VUS="$2"; shift 2;;
    --duration)
      DURATION="$2"; shift 2;;
    *)
      echo "Unknown argument: $1"; exit 1;;
  esac
done

for variant in "${VARIANTS[@]}"; do
  for profile in "${PROFILES[@]}"; do
    echo "\n=== Running variant=$variant profile=$profile ==="
    export RSP_USE_PFS_DEFAULT=$( [ "$variant" = "dhe" ] && echo "true" || echo "false" )
    # Apply network emulation if specified
    if [ "$profile" != "none" ]; then
      sudo "./netem-profiles/$profile.sh" eth0
    fi
    # Start services
    docker compose up -d --build
    # Give services time to initialise
    sleep 5
    # Run k6 workload.  Bind mount the workloads directory into the container so
    # that m2m_full.js is visible inside /workloads.  Without the mount k6
    # will fail to locate the script.
    OUT_JSON="$DATA_DIR/results_${variant}_${profile}.json"
    docker run --rm --network host \
      -v "$DIR/workloads:/workloads" \
      -v "$DATA_DIR:/data" \
      -e EUICC_URL=http://localhost:8003 -i grafana/k6 run \
      --summary-export "/data/$(basename "$OUT_JSON")" \
      /workloads/k6/m2m_full.js
    # Collect metrics (use python3 by default)
    PYTHON_BIN=${PYTHON_BIN:-python3}
    "$PYTHON_BIN" scripts/collect_metrics.py --output "$DATA_DIR/metrics_${variant}_${profile}.csv"
    # Tear down services
    docker compose down
    # Reset netem
    if [ "$profile" != "none" ]; then
      sudo tc qdisc del dev eth0 root || true
    fi
  done
done
echo "All experiments completed.  Results saved in $DATA_DIR"