"""
euicc/main.py
~~~~~~~~~~~~~~~~

Simulation of an embedded UICC (eUICC) / Local Profile Assistant (LPA)
for the M2M RSP protocol.  This service acts as a client to the SM‑SR
and SM‑DP and manages eSIM profiles.  It exposes a small API to
initiate a provisioning session, download a profile and activate it.

Endpoints
---------

* ``POST /session/start`` – begin a new session by sending an ES3
  request to the SM‑SR.  The request body may include a ``use_pfs``
  boolean (default derived from environment).  The endpoint
  returns a session identifier.
* ``POST /profile/download`` – download and decrypt the profile from
  the SM‑SR using ES8.  The decrypted profile is stored in memory.
* ``POST /profile/activate`` – instruct the SM‑SR to activate the
  profile.  Locally marks the profile as active.
* ``/metrics`` – Prometheus metrics.
"""

from __future__ import annotations

import asyncio
import os
from typing import Dict, Optional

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


app = FastAPI(title="M2M RSP eUICC", version="0.1")
logger = get_logger("euicc")
metrics = RSPMetrics()


class LocalSession:
    def __init__(self, session_id: str, use_pfs: bool, client_random: bytes, master_secret: bytes, enc_key: bytes, mac_key: bytes, dek: bytes):
        self.session_id = session_id
        self.use_pfs = use_pfs
        self.client_random = client_random
        self.master_secret = master_secret
        self.enc_key = enc_key
        self.mac_key = mac_key
        self.dek = dek
        self.profile: Optional[bytes] = None
        self.active: bool = False


sessions: Dict[str, LocalSession] = {}

SM_SR_BASE = os.environ.get("SM_SR_URL", "http://localhost:8002")


@app.post("/session/start")
async def start_session(body: dict) -> dict:
    """Begin a provisioning session.

    The request may include ``use_pfs``.  Returns the session ID.
    """
    start_time = asyncio.get_event_loop().time()
    use_pfs = bool(body.get("use_pfs", config.Settings.USE_PFS_DEFAULT))
    client_random = random_bytes(32)
    dh_public_hex = None
    dh_private = None
    if use_pfs:
        # Generate our ECDH key pair.  The public key is returned as
        # uncompressed point bytes which we convert to hex for
        # transmission.  The private key is held locally for computing
        # the shared secret.
        dh_private, dh_public_bytes = crypto.generate_ecdh_keypair()
        dh_public_hex = dh_public_bytes.hex()
    es3_req = ES3Request(
        use_pfs=use_pfs,
        client_random=b2hex(client_random),
        dh_public=dh_public_hex,
    )
    async with httpx.AsyncClient() as client:
        try:
            resp = await client.post(f"{SM_SR_BASE}/es3", json=es3_req.dict(), timeout=10.0)
            resp.raise_for_status()
            es3_resp = ES3Response(**resp.json())
        except Exception as exc:
            metrics.record("es3", asyncio.get_event_loop().time() - start_time, status="error")
            raise HTTPException(status_code=500, detail=f"SM‑SR error: {exc}")
    # Derive master secret locally
    server_random = hex2b(es3_resp.server_random)
    if use_pfs:
        # The server's public key is provided as a hex string of the
        # uncompressed EC point.  Decode it and compute the shared
        # secret using our private ECDH key.
        server_public_bytes = bytes.fromhex(es3_resp.dh_public)
        shared_secret = crypto.compute_ecdh_shared_secret(server_public_bytes, dh_private)
        master_secret = crypto.derive_master_secret_dh(shared_secret, client_random, server_random)
    else:
        master_secret = crypto.derive_master_secret_psk(config.Settings.PSK, client_random, server_random)
    enc_key, mac_key, dek = crypto.derive_session_keys(master_secret)
    sessions[es3_resp.session_id] = LocalSession(
        session_id=es3_resp.session_id,
        use_pfs=use_pfs,
        client_random=client_random,
        master_secret=master_secret,
        enc_key=enc_key,
        mac_key=mac_key,
        dek=dek,
    )
    await simulate_delay(config.Settings.ES3_DELAY_MS)
    await simulate_network_delay()  # Simulate network latency
    duration = asyncio.get_event_loop().time() - start_time
    metrics.record("es3", duration)
    return {"session_id": es3_resp.session_id, "server_random": es3_resp.server_random, "dh_public": es3_resp.dh_public}


@app.post("/profile/download")
async def download_profile(body: dict) -> dict:
    start_time = asyncio.get_event_loop().time()
    session_id = body.get("session_id")
    if not session_id:
        raise HTTPException(status_code=400, detail="session_id required")
    session = sessions.get(session_id)
    if not session:
        metrics.record("es8", asyncio.get_event_loop().time() - start_time, status="error")
        raise HTTPException(status_code=404, detail="Unknown session")
    # Request encrypted profile from SM‑SR
    es8_req = ES8Request(session_id=session_id)
    async with httpx.AsyncClient() as client:
        try:
            resp = await client.post(f"{SM_SR_BASE}/es8", json=es8_req.dict(), timeout=15.0)
            resp.raise_for_status()
            es8_resp = ES8Response(**resp.json())
        except Exception as exc:
            metrics.record("es8", asyncio.get_event_loop().time() - start_time, status="error")
            raise HTTPException(status_code=500, detail=f"SM‑SR error: {exc}")
    # Decrypt and verify
    ciphertext = hex2b(es8_resp.ciphertext)
    mac = hex2b(es8_resp.mac)
    try:
        plaintext = crypto.decrypt_and_verify(session.enc_key, session.mac_key, ciphertext, mac)
    except Exception as exc:
        metrics.record("es8", asyncio.get_event_loop().time() - start_time, status="error")
        raise HTTPException(status_code=500, detail=f"Decryption/MAC error: {exc}")
    # Store profile in session
    session.profile = plaintext
    await simulate_delay(config.Settings.ES8_DELAY_MS)
    await simulate_network_delay()  # Simulate network latency
    duration = asyncio.get_event_loop().time() - start_time
    metrics.record("es8", duration)
    return {"status": "ok", "profile_length": len(plaintext)}


@app.post("/profile/activate")
async def activate_profile(body: dict) -> dict:
    start_time = asyncio.get_event_loop().time()
    session_id = body.get("session_id")
    profile_id = body.get("profile_id", "default")
    if not session_id:
        raise HTTPException(status_code=400, detail="session_id required")
    session = sessions.get(session_id)
    if not session:
        metrics.record("activate", asyncio.get_event_loop().time() - start_time, status="error")
        raise HTTPException(status_code=404, detail="Unknown session")
    # Activate remotely via SM‑SR
    act_req = ActivateRequest(session_id=session_id, profile_id=profile_id)
    async with httpx.AsyncClient() as client:
        try:
            resp = await client.post(f"{SM_SR_BASE}/activate", json=act_req.dict(), timeout=10.0)
            resp.raise_for_status()
            act_resp = ActivateResponse(**resp.json())
        except Exception as exc:
            metrics.record("activate", asyncio.get_event_loop().time() - start_time, status="error")
            raise HTTPException(status_code=500, detail=f"SM‑SR error: {exc}")
    session.active = True
    await simulate_delay(10)
    await simulate_network_delay()  # Simulate network latency
    duration = asyncio.get_event_loop().time() - start_time
    metrics.record("activate", duration)
    return {"status": act_resp.status}


@app.get("/metrics")
async def metrics_endpoint() -> Response:
    return Response(generate_latest(metrics.registry), media_type=CONTENT_TYPE_LATEST)