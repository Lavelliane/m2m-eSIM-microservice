"""
sm_dp/main.py
~~~~~~~~~~~~~~~~

Implementation of the SM‑DP (Subscription Manager Data Preparation)
service for the M2M RSP simulation.  The SM‑DP is responsible for
generating eSIM profiles, deriving session keys and delivering the
encrypted profile to the SM‑SR.  It does not communicate directly with
eUICCs.

Endpoints
---------

* ``POST /register_euicc`` – called by an eUICC during the initial
  registration.  The SM‑DP records the eUICC ID and returns a
  transaction identifier.  In this simulation the transaction ID is
  random and carries no special meaning.
* ``POST /init_session`` – internal endpoint invoked by the SM‑SR
  immediately after the ES3 handshake.  It provides the handshake
  details (random nonces, whether PFS was used and the DH shared
  secret if available) so that the SM‑DP can derive identical session
  keys.
* ``POST /es5`` – part of the ES5/ES6 exchange.  The SM‑SR calls
  this endpoint to request the encrypted profile for a given
  ``session_id`` and ``profile_id``.
* ``/metrics`` – exposes Prometheus metrics.

The SM‑DP stores all session state in memory.  In a real deployment
this state would be persisted or reconstructed on demand.
"""

from __future__ import annotations

import asyncio
import json
import os
import uuid
from typing import Dict, Optional

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse, Response
from prometheus_client import generate_latest, CONTENT_TYPE_LATEST

from ..common import config
from ..common import crypto
from ..common.models import (
    RegisterRequest,
    RegisterResponse,
    ES5Request,
    ES5Response,
)
from ..utils import random_bytes, b2hex, hex2b, simulate_delay, simulate_network_delay, get_logger, RSPMetrics


app = FastAPI(title="M2M RSP SM-DP", version="0.1")
logger = get_logger("sm_dp")
metrics = RSPMetrics()


# Internal session store: maps session_id -> dict with keys enc_key,
# mac_key, dek, and profile_data.
sessions: Dict[str, Dict[str, bytes]] = {}


@app.post("/register_euicc", response_model=RegisterResponse)
async def register_euicc(req: RegisterRequest) -> RegisterResponse:
    start = asyncio.get_event_loop().time()
    logger.info(f"Registering eUICC {req.euicc_id}")
    await simulate_delay(config.Settings.REGISTER_DELAY_MS)
    await simulate_network_delay()  # Simulate network latency
    # Generate a transaction identifier for demonstration purposes
    tx_id = uuid.uuid4().hex
    duration = asyncio.get_event_loop().time() - start
    metrics.record("register", duration)
    return RegisterResponse(transaction_id=tx_id)


@app.post("/init_session")
async def init_session(request: Request) -> JSONResponse:
    """Initialise a session based on handshake parameters.

    Expected JSON fields:

    * ``session_id`` – unique identifier for the session
    * ``client_random`` – hex string
    * ``server_random`` – hex string
    * ``use_pfs`` – boolean
    * ``shared_secret`` – optional hex string (only when ``use_pfs`` is true)
    """
    data = await request.json()
    session_id = data.get("session_id")
    client_random_hex = data.get("client_random")
    server_random_hex = data.get("server_random")
    use_pfs = data.get("use_pfs", False)
    if not session_id or not client_random_hex or not server_random_hex:
        raise HTTPException(status_code=400, detail="Missing required fields")
    client_random = hex2b(client_random_hex)
    server_random = hex2b(server_random_hex)
    if use_pfs:
        shared_secret_hex = data.get("shared_secret")
        if not shared_secret_hex:
            raise HTTPException(status_code=400, detail="shared_secret required when use_pfs=true")
        shared_secret = hex2b(shared_secret_hex)
        master_secret = crypto.derive_master_secret_dh(shared_secret, client_random, server_random)
    else:
        master_secret = crypto.derive_master_secret_psk(config.Settings.PSK, client_random, server_random)
    enc_key, mac_key, dek = crypto.derive_session_keys(master_secret)
    # Generate a dummy profile padded to the configured size.  Use
    # random data to simulate variable content.
    profile = random_bytes(config.Settings.PROFILE_SIZE)
    sessions[session_id] = {
        "enc_key": enc_key,
        "mac_key": mac_key,
        "dek": dek,
        "profile": profile,
    }
    logger.info(f"Initialized session {session_id} (PFS={use_pfs})")
    await simulate_network_delay()  # Simulate network latency
    return JSONResponse({"status": "ok"})


@app.post("/es5", response_model=ES5Response)
async def es5(req: ES5Request) -> ES5Response:
    start = asyncio.get_event_loop().time()
    session = sessions.get(req.session_id)
    if not session:
        metrics.record("es5", asyncio.get_event_loop().time() - start, status="error")
        raise HTTPException(status_code=404, detail="Unknown session")
    await simulate_delay(config.Settings.ES5_DELAY_MS)
    # Encrypt the profile and compute its MAC
    ciphertext, mac = crypto.encrypt_and_authenticate(
        session["enc_key"], session["mac_key"], session["profile"]
    )
    await simulate_network_delay()  # Simulate network latency
    duration = asyncio.get_event_loop().time() - start
    metrics.record("es5", duration)
    return ES5Response(ciphertext=b2hex(ciphertext), mac=b2hex(mac))


@app.get("/metrics")
async def metrics_endpoint() -> Response:
    content = generate_latest(metrics.registry)
    return Response(content, media_type=CONTENT_TYPE_LATEST)