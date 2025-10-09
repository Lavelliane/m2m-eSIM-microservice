"""
utils.py
~~~~~~~~~

Utility helpers for the M2M RSP simulation.  This module provides
functions for generating random bytes, converting between bytes and
hexadecimal strings, sleeping asynchronously to simulate processing
delays, and creating Prometheus metrics.
"""

from __future__ import annotations

import asyncio
import logging
import os
from typing import Optional

from prometheus_client import Histogram, Counter, CollectorRegistry


# ----------------------------------------------------------------------------
# Randomness helpers
# ----------------------------------------------------------------------------

import secrets


def random_bytes(length: int) -> bytes:
    """Return cryptographically secure random bytes."""
    return secrets.token_bytes(length)


def b2hex(data: bytes) -> str:
    """Convert bytes to a lowercase hexadecimal string without prefix."""
    return data.hex()


def hex2b(hex_str: str) -> bytes:
    """Convert a hexadecimal string (with or without 0x) to bytes."""
    if hex_str.startswith("0x") or hex_str.startswith("0X"):
        hex_str = hex_str[2:]
    return bytes.fromhex(hex_str)


async def simulate_delay(ms: int) -> None:
    """Asynchronously sleep for the specified number of milliseconds."""
    if ms <= 0:
        return
    await asyncio.sleep(ms / 1000.0)


def get_network_delay() -> float:
    """Get network delay in seconds based on NETWORK_PROFILE environment variable.
    
    Returns the one-way network delay in seconds. This simulates network latency
    for different connectivity scenarios:
    
    - none: 0ms (no delay)
    - lte: 100ms ± 20ms (Cat-M1 LTE)
    - nb-iot: 250ms ± 50ms (NB-IoT)
    
    The delay includes random jitter for realistic simulation.
    """
    profile = os.environ.get("NETWORK_PROFILE", "none").lower()
    
    if profile == "lte":
        # LTE Cat-M1: 100ms baseline with ±20ms jitter
        base_delay = 0.100  # 100ms
        jitter = secrets.randbelow(41) / 1000.0 - 0.020  # -20ms to +20ms
        return base_delay + jitter
    elif profile == "nb-iot":
        # NB-IoT: 250ms baseline with ±50ms jitter
        base_delay = 0.250  # 250ms
        jitter = secrets.randbelow(101) / 1000.0 - 0.050  # -50ms to +50ms
        return base_delay + jitter
    else:
        # No network emulation
        return 0.0


async def simulate_network_delay() -> None:
    """Simulate network latency based on the configured network profile.
    
    This function should be called before sending HTTP responses to simulate
    realistic network round-trip delays in IoT environments.
    """
    delay = get_network_delay()
    if delay > 0:
        await asyncio.sleep(delay)


# ----------------------------------------------------------------------------
# Logging
# ----------------------------------------------------------------------------

def get_logger(name: str) -> logging.Logger:
    logger = logging.getLogger(name)
    if not logger.handlers:
        handler = logging.StreamHandler()
        formatter = logging.Formatter(
            fmt="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
            datefmt="%Y-%m-%d %H:%M:%S",
        )
        handler.setFormatter(formatter)
        logger.addHandler(handler)
        logger.setLevel(logging.INFO)
    return logger


# ----------------------------------------------------------------------------
# Metrics
# ----------------------------------------------------------------------------

class RSPMetrics:
    """Metrics collector for the M2M RSP flows.

    Defines a set of Prometheus histograms for each protocol phase and a
    counter for successful and failed requests.  Use
    ``histograms['phase'].observe(duration)`` to record the latency of
    a phase in seconds.
    """

    def __init__(self, registry: Optional[CollectorRegistry] = None) -> None:
        self.registry = registry or CollectorRegistry(auto_describe=True)
        self.histograms = {
            phase: Histogram(
                f"rsp_{phase}_duration_seconds",
                f"Duration of {phase} phase in seconds",
                buckets=(0.005, 0.01, 0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5),
                registry=self.registry,
            )
            for phase in ["register", "es3", "es5", "es8", "activate"]
        }
        self.counters = {
            phase: Counter(
                f"rsp_{phase}_total",
                f"Number of {phase} requests processed",
                ['status'],
                registry=self.registry,
            )
            for phase in ["register", "es3", "es5", "es8", "activate"]
        }

        # Register default process and platform collectors.  These expose
        # metrics such as process_cpu_seconds_total, process_resident_memory_bytes,
        # python_gc_objects_collected_total, etc.  Without these collectors
        # Prometheus would not expose CPU or memory usage for our services.
        try:
            from prometheus_client import ProcessCollector, PlatformCollector, GCCollector
            ProcessCollector(registry=self.registry)
            PlatformCollector(registry=self.registry)
            GCCollector(registry=self.registry)
        except Exception:
            # If these collectors are unavailable (older prometheus_client), ignore.
            pass

    def record(self, phase: str, duration: float, status: str = "success") -> None:
        """Record the duration of a phase and increment the corresponding counter."""
        if phase not in self.histograms:
            return
        self.histograms[phase].observe(duration)
        self.counters[phase].labels(status=status).inc()