"""
config.py
~~~~~~~~~~

Centralised configuration for the M2M RSP simulation.  Values are
read from environment variables where possible to make the services
easy to configure in different deployments (e.g. PSK values, whether
to enable PFS by default, etc.).

To override a setting, set the corresponding environment variable
(e.g. ``RSP_PSK=00112233445566778899aabbccddeeff``) before starting
the service.
"""

from __future__ import annotations

import os


def _hex_from_env(name: str, default: str) -> bytes:
    value = os.environ.get(name, default)
    return bytes.fromhex(value)


class Settings:
    """Simple settings object reading configuration from the environment."""

    # Pre‑shared key used when PFS is disabled.  Hexadecimal string.
    PSK: bytes = _hex_from_env("RSP_PSK", "00112233445566778899aabbccddeeff" * 2)
    # Whether to use PFS when the client does not explicitly request it
    USE_PFS_DEFAULT: bool = os.environ.get("RSP_USE_PFS_DEFAULT", "false").lower() in (
        "true",
        "1",
        "yes",
    )
    # Maximum size of a profile in bytes.  Profiles will be padded
    # with random data up to this length to simulate realistic loads.
    PROFILE_SIZE: int = int(os.environ.get("RSP_PROFILE_SIZE", "1024"))
    # Simulated processing delay in milliseconds for each phase.  This
    # helps reproduce the asynchronous behaviour seen in real systems.
    # In a real deployment, network and processing latencies arise
    # naturally from cryptographic computations and constrained
    # environments.  The simulation originally introduced artificial
    # delays to mimic asynchronous behaviour, but these superficial
    # pauses are undesirable when using actual crypto operations.
    # Set default delays to zero; callers may override via
    # environment variables to introduce latency if desired.
    REGISTER_DELAY_MS: int = int(os.environ.get("RSP_REGISTER_DELAY_MS", "0"))
    ES3_DELAY_MS: int = int(os.environ.get("RSP_ES3_DELAY_MS", "0"))
    ES5_DELAY_MS: int = int(os.environ.get("RSP_ES5_DELAY_MS", "0"))
    ES8_DELAY_MS: int = int(os.environ.get("RSP_ES8_DELAY_MS", "0"))

    @classmethod
    def to_dict(cls) -> dict:
        return {
            "psk": cls.PSK.hex(),
            "use_pfs_default": cls.USE_PFS_DEFAULT,
            "profile_size": cls.PROFILE_SIZE,
            "register_delay_ms": cls.REGISTER_DELAY_MS,
            "es3_delay_ms": cls.ES3_DELAY_MS,
            "es5_delay_ms": cls.ES5_DELAY_MS,
            "es8_delay_ms": cls.ES8_DELAY_MS,
        }