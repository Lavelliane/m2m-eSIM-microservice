#!/usr/bin/env python3
"""
collect_metrics.py
~~~~~~~~~~~~~~~~~~~

This script aggregates Prometheus metrics exported by the M2M RSP
services into a simple CSV format.  It fetches the `/metrics`
endpoints from the SM‑DP, SM‑SR and eUICC services, parses the
histogram data and writes a table summarising the number of requests
and total time spent in each phase.  It is intended for quick
inspection rather than precise statistical analysis.  For more
fine‑grained evaluation (e.g. p95/p99), consider using the raw
Prometheus data with PromQL.

Usage::

    python collect_metrics.py --output metrics.csv

You can override the service URLs via command line arguments.
"""

from __future__ import annotations

import argparse
import re
import requests
import csv
from collections import defaultdict


def fetch_metrics(url: str) -> str:
    resp = requests.get(url)
    resp.raise_for_status()
    return resp.text


def parse_histograms(text: str) -> dict:
    """Parse Prometheus histograms from text.

    Returns a mapping of metric_name -> { 'sum': float, 'count': int }
    """
    sum_re = re.compile(r"^(rsp_[^\s]+)_sum\s+(\d+\.\d+)")
    count_re = re.compile(r"^(rsp_[^\s]+)_count\s+(\d+)")
    metrics = {}
    for line in text.splitlines():
        m = sum_re.match(line)
        if m:
            metrics.setdefault(m.group(1), {})['sum'] = float(m.group(2))
            continue
        m = count_re.match(line)
        if m:
            metrics.setdefault(m.group(1), {})['count'] = int(m.group(2))
    return metrics


def collect(endpoints: dict) -> list:
    rows = []
    for name, url in endpoints.items():
        text = fetch_metrics(url)
        hist = parse_histograms(text)
        for metric, vals in hist.items():
            phase = metric.replace("rsp_", "").replace("_duration_seconds", "")
            count = vals.get('count', 0)
            total = vals.get('sum', 0.0)
            avg = total / count if count else 0.0
            rows.append({'service': name, 'phase': phase, 'count': count, 'total_seconds': total, 'avg_seconds': avg})
    return rows


def histogram_quantiles(buckets: dict, quantiles=(0.5, 0.95, 0.99)) -> dict:
    """Compute approximate quantiles from histogram buckets.

    ``buckets`` should be a mapping of bucket upper bound (float) to count
    representing the cumulative count of observations <= that bound.
    Returns a dict mapping quantile to the estimated latency (bucket
    boundary) at that quantile.
    """
    result = {}
    if not buckets:
        return {q: 0.0 for q in quantiles}
    # Sort buckets by upper bound
    sorted_bounds = sorted((float(b), c) for b, c in buckets.items())
    total = sorted_bounds[-1][1]
    if total == 0:
        return {q: 0.0 for q in quantiles}
    for q in quantiles:
        target = q * total
        for bound, count in sorted_bounds:
            if count >= target:
                result[q] = bound
                break
        else:
            # Use the max bound if none found
            result[q] = sorted_bounds[-1][0]
    return result


def parse_counters(text: str) -> dict:
    """Parse Prometheus counters with status labels.

    Returns mapping of phase -> {status -> count}.
    """
    result = defaultdict(lambda: defaultdict(int))
    # Example line: rsp_es3_total{status="success"} 1
    # Extract phase name and status
    count_re = re.compile(r"^rsp_([^\s]+)_total\{status=\"([^\"]+)\"\}\s+(\d+)")
    for line in text.splitlines():
        m = count_re.match(line)
        if m:
            phase = m.group(1)
            status = m.group(2)
            count = int(m.group(3))
            result[phase][status] += count
    return result


def parse_process_metrics(text: str) -> dict:
    """Parse process-level metrics from Prometheus exposition.

    Returns a dict with keys: cpu_seconds, resident_memory_bytes.
    """
    cpu = None
    mem = None
    for line in text.splitlines():
        if line.startswith("process_cpu_seconds_total"):
            parts = line.split()
            if len(parts) == 2:
                cpu = float(parts[1])
        elif line.startswith("process_resident_memory_bytes"):
            parts = line.split()
            if len(parts) == 2:
                mem = float(parts[1])
    return {'cpu_seconds': cpu, 'resident_memory_bytes': mem}


def main() -> None:
    parser = argparse.ArgumentParser(description="Aggregate Prometheus metrics into CSV.")
    parser.add_argument('--sm_dp', default='http://localhost:8001/metrics', help='SM-DP metrics endpoint')
    parser.add_argument('--sm_sr', default='http://localhost:8002/metrics', help='SM-SR metrics endpoint')
    parser.add_argument('--euicc', default='http://localhost:8003/metrics', help='eUICC metrics endpoint')
    parser.add_argument('--output', help='(Deprecated) single CSV output file')
    parser.add_argument('--phase-output', help='CSV file for per-phase metrics')
    parser.add_argument('--service-output', help='CSV file for per-service metrics')
    parser.add_argument('--tdp', type=float, default=15.0, help='Assumed platform TDP in watts for energy proxy')
    args = parser.parse_args()

    endpoints = {'sm_dp': args.sm_dp, 'sm_sr': args.sm_sr, 'euicc': args.euicc}
    all_rows = collect(endpoints)
    # Parse additional metrics and counters
    phase_metrics = []
    service_metrics = []
    total_success_profiles = 0  # number of successful profile activations
    service_cpu = {}
    service_mem = {}
    success_counts = {}  # phase -> total success
    error_counts = {}  # phase -> total errors

    for service, url in endpoints.items():
        text = fetch_metrics(url)
        # Parse histograms and counters
        hist = parse_histograms(text)
        counters = parse_counters(text)
        # Compute p50/p95/p99 for each phase
        buckets = {}
        bucket_re = re.compile(r"^rsp_([^\s]+)_duration_seconds_bucket\{le=\"([^\"]+)\"\}\s+(\d+)")
        for line in text.splitlines():
            m = bucket_re.match(line)
            if m:
                phase = m.group(1)
                le = m.group(2)
                count = int(m.group(3))
                buckets.setdefault(phase, {})[le] = count
        for phase_name in buckets:
            counts = hist.get(f"rsp_{phase_name}", {})
            total = counts.get('count', 0)
            total_sec = counts.get('sum', 0.0)
            avg_sec = total_sec / total if total else 0.0
            q = histogram_quantiles(buckets[phase_name], quantiles=(0.5, 0.95, 0.99))
            p50 = q.get(0.5, 0.0)
            p95 = q.get(0.95, 0.0)
            p99 = q.get(0.99, 0.0)
            # Count successes and errors
            succ = counters.get(phase_name, {}).get('success', 0)
            err = counters.get(phase_name, {}).get('error', 0)
            success_counts[phase_name] = success_counts.get(phase_name, 0) + succ
            error_counts[phase_name] = error_counts.get(phase_name, 0) + err
            phase_metrics.append({
                'service': service,
                'phase': phase_name,
                'count': total,
                'success': succ,
                'error': err,
                'p50_seconds': p50,
                'p95_seconds': p95,
                'p99_seconds': p99,
                'total_seconds': total_sec,
                'avg_seconds': avg_sec,
            })
        # Parse process CPU and memory
        proc = parse_process_metrics(text)
        service_cpu[service] = proc.get('cpu_seconds', 0.0)
        service_mem[service] = proc.get('resident_memory_bytes', 0.0)

    # Compute total successful profile activations from activate phase successes
    total_success_profiles = success_counts.get('activate', 0)
    total_errors_profiles = error_counts.get('activate', 0)

    # Energy proxy multiplier (watts) from TDP and runtime seconds will produce joules
    tdp = args.tdp

    # Compute service-level metrics
    for service in endpoints:
        cpu = service_cpu.get(service, 0.0)
        mem = service_mem.get(service, 0.0)
        # CPU per profile and energy per profile
        cpu_per_profile = cpu / total_success_profiles if total_success_profiles else 0.0
        energy_joules = cpu * tdp  # CPU seconds * watts = joules
        energy_per_profile = energy_joules / total_success_profiles if total_success_profiles else 0.0
        # Throughput: profiles per second (approx).  Use total_success_profiles divided by total seconds across services (max)
        # We approximate runtime as max of cpu seconds across services (rough lower bound).
        runtime_sec = max(service_cpu.values()) if service_cpu else 0.0
        throughput = total_success_profiles / runtime_sec if runtime_sec else 0.0
        # Waste: errors / (success + errors) for activate
        waste = 0.0
        denom = total_success_profiles + total_errors_profiles
        if denom:
            waste = total_errors_profiles / denom
        service_metrics.append({
            'service': service,
            'cpu_seconds': cpu,
            'memory_bytes': mem,
            'energy_joules': energy_joules,
            'profiles_success': total_success_profiles,
            'cpu_per_profile_seconds': cpu_per_profile,
            'energy_per_profile_joules': energy_per_profile,
            'throughput_profiles_per_sec': throughput,
            'waste': waste,
        })

    # Write outputs
    if args.phase_output:
        with open(args.phase_output, 'w', newline='') as f:
            fieldnames = ['service', 'phase', 'count', 'success', 'error', 'p50_seconds', 'p95_seconds', 'p99_seconds', 'total_seconds', 'avg_seconds']
            writer = csv.DictWriter(f, fieldnames=fieldnames)
            writer.writeheader()
            writer.writerows(phase_metrics)
        print(f"Wrote phase metrics to {args.phase_output}")

    if args.service_output:
        with open(args.service_output, 'w', newline='') as f:
            fieldnames = ['service', 'cpu_seconds', 'memory_bytes', 'energy_joules', 'profiles_success', 'cpu_per_profile_seconds', 'energy_per_profile_joules', 'throughput_profiles_per_sec', 'waste']
            writer = csv.DictWriter(f, fieldnames=fieldnames)
            writer.writeheader()
            writer.writerows(service_metrics)
        print(f"Wrote service metrics to {args.service_output}")

    # Backwards compatibility: if --output is provided and neither specific output is given
    if args.output and not (args.phase_output or args.service_output):
        with open(args.output, 'w', newline='') as f:
            writer = csv.DictWriter(f, fieldnames=['service', 'phase', 'count', 'total_seconds', 'avg_seconds'])
            writer.writeheader()
            writer.writerows(all_rows)
        print(f"Wrote summary metrics to {args.output}")


if __name__ == '__main__':
    main()