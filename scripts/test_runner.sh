#!/usr/bin/env bash
#
# test_runner.sh
# ----------------
#
# A comprehensive orchestrator for the M2M RSP testbed.  This script
# allows quick and full‐blown tests across multiple dimensions:
# protocol variant (TLS‑PSK vs TLS‑PFS), network scenario (none,
# NB‑IoT, LTE), hardware profile (A/B/C/D) and workload parameters
# (virtual users and duration).  It spins up the Docker Compose
# services with appropriate resource limits, applies optional netem
# profiles, executes the k6 workload and exports Prometheus metrics.
#
# Usage examples:
#
#   # Quick test with TLS‑PSK, no network emulation, profile A
#   ./scripts/test_runner.sh --variant psk --profile none --hardware A --vus 10 --duration 30s
#
#   # Full run with TLS‑PFS, LTE network and constrained hardware B
#   sudo ./scripts/test_runner.sh --variant dhe --profile lte --hardware B --vus 50 --duration 2m
#
# The script writes metrics into the data/ directory using the naming
# convention metrics_<variant>_<profile>_<hardware>.csv.

set -eo pipefail

# Flags controlling whether to skip starting services or tearing them down.
# By default the script will start the Docker Compose stack and tear it
# down when the run completes.  Passing --skip-start will instruct the
# script to assume the services are already running and skip the
# docker‑compose up, while --no-teardown will leave the services
# running and avoid calling docker‑compose down or resetting netem.
skip_start=false
no_teardown=false

DIR=$(cd "$(dirname "$0")/.." && pwd)
DATA_DIR="$DIR/data"
mkdir -p "$DATA_DIR"

variant="psk"
profile="none"
hardware="A"
vus="10"
duration="30s"

print_usage() {
  echo "Usage: $0 [--variant psk|dhe] [--profile none|nb-iot|lte] [--hardware A|B|C|D] [--vus N] [--duration DURATION]"
  echo "  --variant   Which cryptographic variant to use: psk (TLS 1.2 PSK) or dhe (TLS 1.3 PSK‑(EC)DHE)"
  echo "  --profile   Network profile: none (no netem), nb-iot, or lte"
  echo "  --hardware  Hardware profile: A, B, C or D (resource limits)"
  echo "  --vus       Number of k6 virtual users (default: 10)"
  echo "  --duration  k6 duration (e.g. 30s, 1m, 2m)"
}

while (( "$#" )); do
  case "$1" in
    --variant)
      variant="$2"; shift 2;;
    --profile)
      profile="$2"; shift 2;;
    --hardware)
      hardware="$2"; shift 2;;
    --vus)
      vus="$2"; shift 2;;
    --duration)
      duration="$2"; shift 2;;
    --skip-start)
      skip_start=true; shift 1;;
    --no-teardown)
      no_teardown=true; shift 1;;
    -h|--help)
      print_usage; exit 0;;
    *)
      echo "Unknown argument: $1"; print_usage; exit 1;;
  esac
done

# Determine whether PFS should be used based on variant
if [[ "$variant" == "dhe" ]]; then
  export RSP_USE_PFS_DEFAULT="true"
else
  export RSP_USE_PFS_DEFAULT="false"
fi

# Determine resource limits per service based on hardware profile.
# Each profile defines CPU and memory limits for sm-dp, sm-sr and euicc.
case "$hardware" in
  A|a)
    dp_cpus="0.2"; dp_mem="256M"
    sr_cpus="0.2"; sr_mem="256M"
    euicc_cpus="0.1"; euicc_mem="128M"
    ;;
  B|b)
    dp_cpus="1"; dp_mem="1G"
    sr_cpus="0.5"; sr_mem="512M"
    euicc_cpus="0.5"; euicc_mem="512M"
    ;;
  C|c)
    dp_cpus="2"; dp_mem="4G"
    sr_cpus="2"; sr_mem="2G"
    euicc_cpus="1"; euicc_mem="1G"
    ;;
  D|d)
    dp_cpus="4"; dp_mem="8G"
    sr_cpus="4"; sr_mem="4G"
    euicc_cpus="2"; euicc_mem="2G"
    ;;
  *)
    echo "Unknown hardware profile: $hardware"; exit 1;;
esac

# Create a temporary override file for resource limits
OVERRIDE_FILE="$DIR/docker-compose.override.yml"

# Only generate the override file if we plan to start the services.
if [[ "$skip_start" != "true" ]]; then
cat > "$OVERRIDE_FILE" <<YAML
services:
  sm-dp:
    deploy:
      resources:
        limits:
          cpus: "$dp_cpus"
          memory: "$dp_mem"
  sm-sr:
    deploy:
      resources:
        limits:
          cpus: "$sr_cpus"
          memory: "$sr_mem"
  euicc:
    deploy:
      resources:
        limits:
          cpus: "$euicc_cpus"
          memory: "$euicc_mem"
YAML
fi

# Apply network emulation if requested
reset_netem() {
  # Determine interface to reset.  Prefer NET_IFACE if set; otherwise
  # auto‑detect the default route interface.  Ignore errors if qdisc is not set.
  local iface="${NET_IFACE:-}" 
  if [[ -z "$iface" ]]; then
    iface=$(ip -o -4 route show to default 2>/dev/null | awk '{print $5}' | head -n1)
  fi
  if [[ -n "$iface" ]]; then
    sudo tc qdisc del dev "$iface" root 2>/dev/null || true
  fi
}

apply_netem() {
  local profile_name="$1"
  if [[ "$profile_name" == "none" ]]; then
    return
  fi
  # Determine interface if not provided via NET_IFACE
  if [[ -z "${NET_IFACE:-}" ]]; then
    NET_IFACE=$(ip -o -4 route show to default 2>/dev/null | awk '{print $5}' | head -n1)
    export NET_IFACE
  fi
  if [[ -z "$NET_IFACE" ]]; then
    echo "[ERROR] Could not auto-detect default interface. Set NET_IFACE=... explicitly." >&2
    exit 1
  fi
  if [[ -f "$DIR/netem-profiles/${profile_name}.sh" ]]; then
    sudo "$DIR/netem-profiles/${profile_name}.sh" "$NET_IFACE"
  else
    echo "Unknown network profile: $profile_name" >&2
    exit 1
  fi
}

# Bring up services with override
echo "\n--- Starting services: variant=$variant, profile=$profile, hardware=$hardware, VUs=$vus, duration=$duration ---"
apply_netem "$profile"
if [[ "$skip_start" != "true" ]]; then
  docker compose -f "$DIR/docker-compose.yml" -f "$OVERRIDE_FILE" --compatibility up -d --build
  # Give services time to start
  sleep 5
else
  echo "[INFO] Skipping service startup (services assumed to be running)"
fi

# Run k6 workload.  Bind mount both the workloads directory and the
# data directory.  We use --summary-export to write a JSON summary
# directly into the host's data folder instead of relying on the
# experimental json output plugin.  Without the mounts the script
# would fail to locate the test or write the summary.
K6_OUT_JSON="$DATA_DIR/k6_${variant}_${profile}_${hardware}.json"
docker run --rm --network host \
  -v "$DIR/workloads:/workloads" \
  -v "$DATA_DIR:/data" \
  -e EUICC_URL=http://localhost:8003 -i grafana/k6 run \
  --vus "$vus" --duration "$duration" \
  --summary-export "/data/$(basename "$K6_OUT_JSON")" \
  /workloads/k6/m2m_full.js

# Collect metrics using python3 by default.  Use the PYTHON_BIN environment
# variable if set; otherwise fall back to python3.
PYTHON_BIN=${PYTHON_BIN:-python3}
PHASE_METRICS_FILE="$DATA_DIR/metrics_phase_${variant}_${profile}_${hardware}.csv"
SERVICE_METRICS_FILE="$DATA_DIR/metrics_service_${variant}_${profile}_${hardware}.csv"
# Use the TDP specified via environment variable or default to 15.0
TDP_VALUE="${TDP_VALUE:-15.0}"
"$PYTHON_BIN" "$DIR/scripts/collect_metrics.py" \
  --phase-output "$PHASE_METRICS_FILE" \
  --service-output "$SERVICE_METRICS_FILE" \
  --tdp "$TDP_VALUE"

# Tear down services
if [[ "$no_teardown" != "true" ]]; then
  # Tear down services if we started them
  if [[ "$skip_start" != "true" ]]; then
    docker compose -f "$DIR/docker-compose.yml" -f "$OVERRIDE_FILE" --compatibility down
  else
    echo "[INFO] Skipping service teardown"
  fi
  # Reset network emulation
  reset_netem
else
  echo "[INFO] Skipping teardown; services and netem remain active"
fi

# Remove temporary override file if it exists and we created it
if [[ -f "$OVERRIDE_FILE" && "$skip_start" != "true" ]]; then
  rm -f "$OVERRIDE_FILE"
fi

echo "\nResults saved to:"
echo "  k6 summary JSON: $K6_OUT_JSON"
echo "  Phase metrics CSV: $PHASE_METRICS_FILE"
echo "  Service metrics CSV: $SERVICE_METRICS_FILE"