"""
sm_sr/main.py
~~~~~~~~~~~~~~~~

Implementation of the SM‑SR (Subscription Manager Secure Routing)
service for the M2M RSP simulation.  The SM‑SR mediates between the
eUICC and the SM‑DP.  It performs the ES3 handshake, derives session
keys, initialises the session in the SM‑DP and proxies subsequent
requests for the encrypted profile.  It also tracks which profile is
currently active on behalf of the eUICC.

Endpoints
---------

* ``POST /es3`` – the eUICC initiates the handshake.  The SM‑SR
  responds with its random nonce and optional DH public value and
  stores session keys locally.  It calls the SM‑DP to create a
  corresponding session.
* ``POST /es8`` – the eUICC requests the encrypted profile.  The
  SM‑SR forwards the request to the SM‑DP and returns the ciphertext
  and MAC to the eUICC.  In the RSP specification this phase is
  actually ES8; ES5/6 occurs between SM‑SR and SM‑DP.
* ``POST /activate`` – eUICC instructs SM‑SR to mark a profile as
  active.
* ``/metrics`` – Prometheus metrics.
"""

from __future__ import annotations

import asyncio
import os
import uuid
from typing import Dict

import httpx
from fastapi import FastAPI, HTTPException
from fastapi.responses import Response
from prometheus_client import generate_latest, CONTENT_TYPE_LATEST

from ..common import config
from ..common import crypto
from ..common.models import (
    ES3Request,
    ES3Response,
    ES8Request,
    ES8Response,
    ActivateRequest,
    ActivateResponse,
)
from ..utils import random_bytes, b2hex, hex2b, simulate_delay, simulate_network_delay, get_logger, RSPMetrics


app = FastAPI(title="M2M RSP SM-SR", version="0.1")
logger = get_logger("sm_sr")
metrics = RSPMetrics()


class SessionInfo:
    def __init__(
        self,
        session_id: str,
        client_random: bytes,
        server_random: bytes,
        enc_key: bytes,
        mac_key: bytes,
        dek: bytes,
    ):
        self.session_id = session_id
        self.client_random = client_random
        self.server_random = server_random
        self.enc_key = enc_key
        self.mac_key = mac_key
        self.dek = dek
        self.active_profile: str | None = None


# Local session store: maps session_id -> SessionInfo
sessions: Dict[str, SessionInfo] = {}

# Determine SM‑DP base URL from environment.  Default to localhost.
SM_DP_BASE = os.environ.get("SM_DP_URL", "http://localhost:8001")


@app.post("/es3", response_model=ES3Response)
async def es3(req: ES3Request) -> ES3Response:
    start_time = asyncio.get_event_loop().time()
    logger.info(f"ES3 initiated (use_pfs={req.use_pfs})")
    client_random = hex2b(req.client_random)
    # Generate server random
    server_random = random_bytes(32)
    use_pfs = req.use_pfs or config.Settings.USE_PFS_DEFAULT
    if use_pfs:
        # Perform ECDH key exchange.  The client's public key is
        # encoded in uncompressed form and provided as a hex string.
        if not req.dh_public:
            raise HTTPException(status_code=400, detail="DH public value required when use_pfs=true")
        client_public_bytes = bytes.fromhex(req.dh_public)
        # Generate our ECDH key pair and compute the shared secret
        private_key, public_key_bytes = crypto.generate_ecdh_keypair()
        shared_secret = crypto.compute_ecdh_shared_secret(client_public_bytes, private_key)
        master_secret = crypto.derive_master_secret_dh(shared_secret, client_random, server_random)
        dh_public_hex = public_key_bytes.hex()
        shared_secret_hex = shared_secret.hex()
    else:
        master_secret = crypto.derive_master_secret_psk(config.Settings.PSK, client_random, server_random)
        dh_public_hex = None
        shared_secret_hex = None
    enc_key, mac_key, dek = crypto.derive_session_keys(master_secret)
    session_id = uuid.uuid4().hex
    # Store session locally
    sessions[session_id] = SessionInfo(
        session_id=session_id,
        client_random=client_random,
        server_random=server_random,
        enc_key=enc_key,
        mac_key=mac_key,
        dek=dek,
    )
    # Asynchronously call SM‑DP to initialise the session
    async with httpx.AsyncClient() as client:
        try:
            payload = {
                "session_id": session_id,
                "client_random": b2hex(client_random),
                "server_random": b2hex(server_random),
                "use_pfs": use_pfs,
            }
            if use_pfs:
                payload["shared_secret"] = shared_secret_hex
            await client.post(f"{SM_DP_BASE}/init_session", json=payload, timeout=8.0)
        except Exception as exc:
            logger.error(f"Failed to init session in SM‑DP: {exc}")
            # The SM‑DP may be unavailable; still create session locally
    await simulate_delay(config.Settings.ES3_DELAY_MS)
    await simulate_network_delay()  # Simulate network latency
    duration = asyncio.get_event_loop().time() - start_time
    metrics.record("es3", duration)
    return ES3Response(
        session_id=session_id,
        server_random=b2hex(server_random),
        dh_public=dh_public_hex,
    )


@app.post("/es8", response_model=ES8Response)
async def es8(req: ES8Request) -> ES8Response:
    start_time = asyncio.get_event_loop().time()
    session = sessions.get(req.session_id)
    if not session:
        metrics.record("es8", asyncio.get_event_loop().time() - start_time, status="error")
        raise HTTPException(status_code=404, detail="Unknown session")
    # Forward request to SM‑DP /es5 to fetch encrypted profile
    async with httpx.AsyncClient() as client:
        try:
            es5_req = {"session_id": req.session_id, "profile_id": "default"}
            resp = await client.post(f"{SM_DP_BASE}/es5", json=es5_req, timeout=15.0)
            resp.raise_for_status()
            data = resp.json()
            ciphertext_hex = data["ciphertext"]
            mac_hex = data["mac"]
        except Exception as exc:
            duration = asyncio.get_event_loop().time() - start_time
            metrics.record("es8", duration, status="error")
            raise HTTPException(status_code=500, detail=f"SM‑DP error: {exc}")
    await simulate_delay(config.Settings.ES8_DELAY_MS)
    await simulate_network_delay()  # Simulate network latency
    duration = asyncio.get_event_loop().time() - start_time
    metrics.record("es8", duration)
    return ES8Response(ciphertext=ciphertext_hex, mac=mac_hex)


@app.post("/activate", response_model=ActivateResponse)
async def activate(req: ActivateRequest) -> ActivateResponse:
    start_time = asyncio.get_event_loop().time()
    session = sessions.get(req.session_id)
    if not session:
        metrics.record("activate", asyncio.get_event_loop().time() - start_time, status="error")
        raise HTTPException(status_code=404, detail="Unknown session")
    # Mark the profile as active
    session.active_profile = req.profile_id
    await simulate_delay(10)
    await simulate_network_delay()  # Simulate network latency
    duration = asyncio.get_event_loop().time() - start_time
    metrics.record("activate", duration)
    return ActivateResponse(status=f"Profile {req.profile_id} activated")


@app.get("/metrics")
async def metrics_endpoint() -> Response:
    return Response(generate_latest(metrics.registry), media_type=CONTENT_TYPE_LATEST)