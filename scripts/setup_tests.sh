#!/usr/bin/env bash
#
# setup_tests.sh
# ----------------
#
# This convenience script orchestrates quick and full test suites for
# the M2M RSP simulator.  It leverages the ``test_runner.sh``
# orchestrator to spin up the Docker Compose stack with appropriate
# resource limits, optional network emulation, execute the k6
# workload and collect Prometheus metrics.  The goal is to make it
# easy to run a single quick sanity test or the full matrix of
# experiments across cryptographic variants, network profiles and
# hardware profiles.
#
# Usage:
#   ./scripts/setup_tests.sh --quick     # run a single quick test
#   ./scripts/setup_tests.sh             # run the full test matrix

set -eo pipefail

DIR=$(cd "$(dirname "$0")/.." && pwd)

# Default behaviour runs the full suite.  Pass --quick to run one
# representative test for a fast sanity check.
quick=false
for arg in "$@"; do
  if [[ "$arg" == "--quick" ]]; then
    quick=true
  fi
done

if $quick; then
  echo "Running quick test (TLS‑PSK, no netem, hardware C, 10 VUs, 30s)..."
  "$DIR/scripts/test_runner.sh" \
    --variant psk \
    --profile none \
    --hardware C \
    --vus 10 \
    --duration 30s
else
  echo "Running full test suite across variants, profiles and hardware..."
  variants=(psk dhe)
  profiles=(none nb-iot lte)
  hardware_list=(A B C D)
  vus=10
  duration="1m"
  for variant in "${variants[@]}"; do
    for profile in "${profiles[@]}"; do
      for hw in "${hardware_list[@]}"; do
        echo "\n=== Test: variant=$variant profile=$profile hardware=$hw ==="
        "$DIR/scripts/test_runner.sh" \
          --variant "$variant" \
          --profile "$profile" \
          --hardware "$hw" \
          --vus "$vus" \
          --duration "$duration"
      done
    done
  done
fi