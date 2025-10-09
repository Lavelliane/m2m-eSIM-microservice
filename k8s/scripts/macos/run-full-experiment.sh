#!/usr/bin/env bash
#
# run-full-experiment.sh
# ----------------------
# Automated M2M RSP experiment comparing 4 hardware profiles across 3 network conditions
# Runs 12 tests total: Profiles A/B/C/D × Networks none/nb-iot/lte
#
# Usage:
#   ./run-full-experiment.sh [--euicc-count N] [--iterations N]

set -e

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO_ROOT=$(cd "$SCRIPT_DIR/../../.." && pwd)

# Default configuration
EUICC_COUNT=20
ITERATIONS=10
USE_PFS="false"

# Hardware and network profiles to test
PROFILES=(A B C D)
NETWORKS=(none nb-iot lte)

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --euicc-count)
            EUICC_COUNT="$2"
            shift 2
            ;;
        --iterations)
            ITERATIONS="$2"
            shift 2
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --euicc-count N    Number of eUICC pods (default: 20)"
            echo "  --iterations N     Provisioning iterations per test (default: 10)"
            echo ""
            echo "Configuration:"
            echo "  Hardware Profiles: A, B, C, D"
            echo "  Network Profiles:  none, nb-iot, lte"
            echo "  Total Tests:       12 (4 profiles × 3 networks)"
            echo "  PFS:               Disabled (realistic baseline)"
            echo ""
            echo "Estimated Time: 2.5-3 hours"
            echo ""
            exit 0
            ;;
        *)
            echo "Unknown option: $1"
            exit 1
            ;;
    esac
done

# Generate unique experiment ID
EXPERIMENT_ID=$(date +%Y%m%d_%H%M%S)
EXPERIMENT_DIR="$REPO_ROOT/experiments/$EXPERIMENT_ID"
METRICS_DIR="$EXPERIMENT_DIR/metrics"
LOG_FILE="$EXPERIMENT_DIR/experiment_log.txt"

# Create experiment directory
mkdir -p "$EXPERIMENT_DIR"
mkdir -p "$METRICS_DIR"

# Cleanup function
cleanup() {
    echo ""
    echo "=========================================="
    echo "Experiment interrupted or completed"
    echo "=========================================="
    echo ""
    echo "Performing final cleanup..."
    cd "$SCRIPT_DIR"
    ./teardown-macos.sh --force || true
    echo "Cleanup complete."
}
trap cleanup EXIT

# Logging function
log() {
    echo "$@" | tee -a "$LOG_FILE"
}

# Start experiment
{
    echo "=========================================="
    echo "M2M RSP Full Experiment"
    echo "=========================================="
    echo "Experiment ID:     $EXPERIMENT_ID"
    echo "eUICC Count:       $EUICC_COUNT"
    echo "Iterations:        $ITERATIONS per test"
    echo "Hardware Profiles: ${PROFILES[*]}"
    echo "Network Profiles:  ${NETWORKS[*]}"
    echo "Total Tests:       $((${#PROFILES[@]} * ${#NETWORKS[@]}))"
    echo "PFS:               $USE_PFS"
    echo "=========================================="
    echo ""
    echo "Start Time: $(date)"
    echo "Estimated Duration: 2.5-3 hours"
    echo ""
} | tee "$LOG_FILE"

# Save experiment configuration
cat > "$EXPERIMENT_DIR/experiment_config.json" <<EOF
{
  "experiment_id": "$EXPERIMENT_ID",
  "start_time": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "configuration": {
    "euicc_count": $EUICC_COUNT,
    "iterations": $ITERATIONS,
    "use_pfs": $USE_PFS,
    "hardware_profiles": $(printf '%s\n' "${PROFILES[@]}" | jq -R . | jq -s .),
    "network_profiles": $(printf '%s\n' "${NETWORKS[@]}" | jq -R . | jq -s .)
  },
  "total_tests": $((${#PROFILES[@]} * ${#NETWORKS[@]}))
}
EOF

log "Configuration saved to: $EXPERIMENT_DIR/experiment_config.json"
log ""

# Test counter
TEST_NUM=0
TOTAL_TESTS=$((${#PROFILES[@]} * ${#NETWORKS[@]}))

# Main experiment loop
for profile in "${PROFILES[@]}"; do
    for network in "${NETWORKS[@]}"; do
        TEST_NUM=$((TEST_NUM + 1))
        
        log "=========================================="
        log "Test $TEST_NUM/$TOTAL_TESTS: Profile $profile × Network $network"
        log "=========================================="
        log "Start: $(date)"
        log ""
        
        TEST_START=$(date +%s)
        
        # Deploy with specific configuration
        log "[Step 1/4] Deploying infrastructure..."
        if ! "$SCRIPT_DIR/setup-macos.sh" \
            --euicc-count "$EUICC_COUNT" \
            --hardware-profile "$profile" \
            --network-profile "$network" \
            --use-pfs "$USE_PFS" >> "$LOG_FILE" 2>&1; then
            log "ERROR: Deployment failed for Profile $profile × Network $network"
            log "Skipping this test and continuing..."
            log ""
            continue
        fi
        log "✓ Deployment complete"
        
        # Wait for pods to stabilize
        log ""
        log "[Step 2/4] Waiting for pods to stabilize (30s)..."
        sleep 30
        log "✓ Pods stabilized"
        
        # Run simulation
        log ""
        log "[Step 3/4] Running simulation ($ITERATIONS iterations)..."
        if ! "$SCRIPT_DIR/run-simulation-macos.sh" \
            --iterations "$ITERATIONS" \
            --use-pfs "$USE_PFS" \
            --collect-metrics true >> "$LOG_FILE" 2>&1; then
            log "ERROR: Simulation failed for Profile $profile × Network $network"
            log "Continuing to next test..."
        else
            log "✓ Simulation complete"
            
            # Copy metrics to experiment directory
            log ""
            log "[Step 4/4] Archiving metrics..."
            LATEST_METRICS=$(ls -t "$REPO_ROOT/data/metrics/"*_profile-${profile}_*_network-${network}_*.csv 2>/dev/null | head -3)
            if [ -n "$LATEST_METRICS" ]; then
                for file in $LATEST_METRICS; do
                    cp "$file" "$METRICS_DIR/"
                    log "  ✓ Copied $(basename $file)"
                done
            else
                log "  ⚠ No metrics found for this test"
            fi
        fi
        
        # Teardown
        log ""
        log "Tearing down infrastructure..."
        "$SCRIPT_DIR/teardown-macos.sh" --force >> "$LOG_FILE" 2>&1 || true
        log "✓ Teardown complete"
        
        TEST_END=$(date +%s)
        TEST_DURATION=$((TEST_END - TEST_START))
        
        log ""
        log "Test $TEST_NUM complete in ${TEST_DURATION}s"
        log "Remaining tests: $((TOTAL_TESTS - TEST_NUM))"
        log ""
        
        # Cool-down between tests
        if [ $TEST_NUM -lt $TOTAL_TESTS ]; then
            log "Cool-down period (20s)..."
            sleep 20
        fi
        
    done
done

# Experiment complete
{
    echo ""
    echo "=========================================="
    echo "Experiment Complete!"
    echo "=========================================="
    echo ""
    echo "Experiment ID: $EXPERIMENT_ID"
    echo "End Time: $(date)"
    echo "Tests Completed: $TEST_NUM/$TOTAL_TESTS"
    echo ""
    echo "Results Location:"
    echo "  $EXPERIMENT_DIR"
    echo ""
    echo "Contents:"
    echo "  - metrics/             ($(ls $METRICS_DIR/*.csv 2>/dev/null | wc -l | tr -d ' ') CSV files)"
    echo "  - experiment_config.json"
    echo "  - experiment_log.txt"
    echo ""
    echo "Next Steps:"
    echo "  1. Activate Python environment:"
    echo "     source $SCRIPT_DIR/venv/bin/activate"
    echo ""
    echo "  2. Run analysis:"
    echo "     python $SCRIPT_DIR/analyze-experiment.py --experiment-id $EXPERIMENT_ID"
    echo ""
    echo "  3. View graphs:"
    echo "     open $EXPERIMENT_DIR/graphs/"
    echo ""
} | tee -a "$LOG_FILE"

