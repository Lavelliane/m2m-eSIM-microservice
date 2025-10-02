# Metrics Collection Simplification

## Summary

Simplified the resource metrics collection in the Kubernetes fleet orchestrator to capture CPU and memory usage **once per provisioning session** instead of using a start/end approach.

## Changes Made

### 1. fleet_orchestrator.py

**Before:**
- Captured metrics at the **start** of each provisioning session
- Captured metrics at the **end** of each provisioning session (in success and all error paths)
- CSV output had 4 columns: `cpu_millicores_start`, `cpu_millicores_end`, `memory_mb_start`, `memory_mb_end`

**After:**
- Captures metrics **once** after provisioning completes (success or failure)
- Single measurement at the end of the session
- CSV output has 2 columns: `cpu_millicores`, `memory_mb`

**Rationale:**
- Simpler and cleaner approach
- Single snapshot of resource usage is sufficient for performance analysis
- Reduces complexity in the code and output files
- The metrics are captured after the provisioning work is complete, showing the actual resource consumption

### 2. CSV Output Format

**New header:**
```csv
iteration,euicc_name,status,duration,es3_time,es8_time,activate_time,cpu_millicores,memory_mb,error
```

**Example row:**
```csv
1,euicc-0,success,3.456,1.234,1.890,0.332,45.2,58.4,
```

### 3. PERFORMANCE_TUNING.md

Updated the documentation to:
- Remove references to start/end metrics
- Add note explaining that CPU and memory are captured once after each provisioning session
- Simplified the Expected Results Comparison table

## Usage

The metrics collection happens automatically in the orchestrator. No configuration changes needed.

To run a simulation and see the new simplified metrics:

```bash
cd k8s/scripts
./run-simulation.sh --iterations 10 --use-pfs false
```

Results will be saved to `/tmp/m2m-rsp-results/fleet_summary_*.csv` with the new simplified format.

## Technical Details

The metrics are collected using the Kubernetes Metrics API (`metrics.k8s.io/v1beta1`) which provides current CPU and memory usage for each pod. The collection happens in the `provision_profile()` method after all provisioning phases complete (or after any error occurs).

### Code Location

**File:** `k8s/orchestrator/fleet_orchestrator.py`

**Key method:** `provision_profile()` (lines 207-210)

```python
# Get resource metrics once after completion (success or failure)
metrics = self._get_pod_metrics(euicc["name"])
result["cpu_millicores"] = metrics.get("cpu_millicores")
result["memory_mb"] = metrics.get("memory_mb")
```

**CSV export:** `export_results()` (lines 272-291)

---

**Last Updated:** 2025-10-01  
**Author:** M2M RSP Simulation Team
