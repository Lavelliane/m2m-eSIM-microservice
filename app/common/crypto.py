"""
crypto.py
~~~~~~~~~~

Pure‑Python cryptographic primitives used by the M2M RSP simulation.

This module avoids external dependencies such as pycryptodome by
implementing the necessary operations (Diffie–Hellman, HKDF, stream
cipher and HMAC) with built‑in Python libraries.  The goal is to
approximate the computational characteristics of the real protocol
while remaining entirely self‑contained.

**Warning**:  The constructions herein are for simulation and
educational purposes only.  They are **not** suitable for real‑world
cryptographic use.
"""

from __future__ import annotations

import hashlib
import hmac
import secrets
import struct
from typing import Tuple, List

# New imports from the ``cryptography`` package.  These provide
# modern primitives for ECDH key exchange, HKDF, AES encryption and
# CMAC authentication.  By leveraging these implementations the
# simulation more closely reflects the cost and behaviour of the
# GSMA M2M RSP cryptographic flows.
from cryptography.hazmat.primitives import hashes
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.cmac import CMAC
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from cryptography.hazmat.backends import default_backend

# 2048‑bit MODP group from RFC 3526 (group 14).  This prime is used
# here to simulate an ECDHE‑like key exchange using classical DH.
# Legacy 2048‑bit MODP group from RFC 3526 (group 14).  Retained for
# backward compatibility when PFS is disabled or when the caller
# explicitly prefers classical DH.  New ECDH implementations are
# provided below for a more realistic simulation.
DH_P = int(
    "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E08"
    "8A67CC74020BBEA63B139B22514A08798E3404DD"
    "EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245"
    "E485B576625E7EC6F44C42E9A63A36210000000000090563",
    16,
)
DH_G = 2

def generate_dh_keypair() -> Tuple[int, int]:
    """Generate a Diffie–Hellman private/public key pair.

    The private key is chosen uniformly at random from 2..DH_P-2.
    Returns (private, public) where public = g^private mod p.

    This function is retained for backwards compatibility but is no
    longer used when PFS is enabled.  See ``generate_ecdh_keypair``
    for the recommended elliptic‑curve variant.
    """
    private = secrets.randbelow(DH_P - 2) + 2
    public = pow(DH_G, private, DH_P)
    return private, public

def compute_dh_shared_secret(their_public: int, private: int) -> bytes:
    """Compute the classical DH shared secret given the other party's public key.

    This method is retained for backwards compatibility.  For PFS,
    use ``compute_ecdh_shared_secret`` with elliptic curves instead.
    """
    secret_int = pow(their_public, private, DH_P)
    # Convert to fixed‑length big‑endian byte string
    secret_len = (DH_P.bit_length() + 7) // 8
    return secret_int.to_bytes(secret_len, byteorder="big")

# Elliptic‑curve Diffie–Hellman (ECDH) primitives
def generate_ecdh_keypair() -> Tuple[ec.EllipticCurvePrivateKey, bytes]:
    """
    Generate an ECDH private/public key pair using the NIST P‑256 curve.

    Returns the private key object and the public key encoded in the
    uncompressed X9.62 format (65 bytes: 0x04 || X || Y).  The hex
    representation of the public key bytes can be sent over the wire.
    """
    private_key = ec.generate_private_key(ec.SECP256R1(), backend=default_backend())
    public_key = private_key.public_key()
    public_bytes = public_key.public_bytes(
        encoding=ec.Encoding.X962,
        format=ec.PublicFormat.UncompressedPoint,
    )
    return private_key, public_bytes

def compute_ecdh_shared_secret(peer_public_bytes: bytes, private_key: ec.EllipticCurvePrivateKey) -> bytes:
    """
    Compute the ECDH shared secret given the peer's public key bytes and our private key.

    The peer's public key must be encoded in uncompressed X9.62 format.
    Returns the raw shared secret bytes (x‑coordinate of the ECDH point).
    """
    peer_public_key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), peer_public_bytes)
    shared_secret = private_key.exchange(ec.ECDH(), peer_public_key)
    return shared_secret


def hkdf_extract(salt: bytes, input_key_material: bytes) -> bytes:
    """HKDF‑Extract step using HMAC‑SHA256."""
    return hmac.new(salt, input_key_material, hashlib.sha256).digest()


def hkdf_expand(pseudo_random_key: bytes, info: bytes, length: int) -> bytes:
    """HKDF‑Expand step using HMAC‑SHA256."""
    blocks = []
    output = b""
    counter = 1
    prev = b""
    while len(output) < length:
        data = prev + info + struct.pack("B", counter)
        prev = hmac.new(pseudo_random_key, data, hashlib.sha256).digest()
        output += prev
        counter += 1
    return output[:length]


def derive_master_secret_psk(psk: bytes, client_random: bytes, server_random: bytes) -> bytes:
    """Derive a master secret from a pre‑shared key and nonces.

    This function emulates the master secret derivation in TLS‑PSK.  It
    computes HMAC‑SHA256 keyed with the PSK over the concatenation of
    the client and server random values.  This approach is used when
    Perfect Forward Secrecy is disabled.
    """
    return hmac.new(psk, client_random + server_random, hashlib.sha256).digest()


def derive_master_secret_dh(shared_secret: bytes, client_random: bytes, server_random: bytes) -> bytes:
    """Derive a master secret from a shared secret and nonces.

    When PFS is enabled the shared secret will be produced by an ECDH
    exchange.  We derive the master secret using HKDF with a salt
    computed from the concatenated nonces and a fixed info string.  A
    32‑byte master secret is returned.
    """
    # Use SHA‑256 over the concatenated randoms as salt.  This ties
    # the master secret to the handshake nonces.
    salt = hashlib.sha256(client_random + server_random).digest()
    hkdf = HKDF(
        algorithm=hashes.SHA256(),
        length=32,
        salt=salt,
        info=b"m2m_rsp_sim master secret",
        backend=default_backend(),
    )
    return hkdf.derive(shared_secret)


def derive_session_keys(master_secret: bytes) -> Tuple[bytes, bytes, bytes]:
    """Derive encryption, authentication and DEK keys from the master secret.

    Uses HKDF‑Expand with SHA‑256 to generate 96 bytes of output.  The
    first 32 bytes form the AES encryption key, the next 32 bytes
    serve as the CMAC key and the final 32 bytes act as a Data
    Encryption Key (DEK) used during profile preparation.
    """
    hkdf = HKDF(
        algorithm=hashes.SHA256(),
        length=96,
        salt=None,
        info=b"m2m_rsp_sim session keys",
        backend=default_backend(),
    )
    okm = hkdf.derive(master_secret)
    return okm[:32], okm[32:64], okm[64:96]


def stream_encrypt(key: bytes, plaintext: bytes) -> bytes:
    """Legacy stream cipher used in earlier versions of the simulation.

    This function is retained for backwards compatibility but is no longer
    used by default.  It encrypts plaintext using a simple XOR
    keystream derived from SHA‑256.  See ``encrypt_and_authenticate``
    for the modern AES‑CTR implementation.
    """
    ciphertext = bytearray()
    counter = 0
    for i in range(0, len(plaintext), 32):
        block = plaintext[i : i + 32]
        digest = hashlib.sha256(key + struct.pack(">I", counter)).digest()
        keystream = digest[: len(block)]
        ciphertext.extend(bytes(b ^ k for b, k in zip(block, keystream)))
        counter += 1
    return bytes(ciphertext)


def stream_decrypt(key: bytes, ciphertext: bytes) -> bytes:
    """Decrypt ciphertext encrypted with ``stream_encrypt``.

    Because XOR is symmetric, decryption is identical to encryption.
    This function is unused when the modern AES‑CTR cipher is enabled.
    """
    return stream_encrypt(key, ciphertext)


def hmac_sha256(key: bytes, data: bytes) -> bytes:
    """Compute an HMAC‑SHA256 of the given data."""
    return hmac.new(key, data, hashlib.sha256).digest()


def encrypt_and_authenticate(enc_key: bytes, mac_key: bytes, plaintext: bytes) -> Tuple[bytes, bytes]:
    """Encrypt and authenticate a message using AES‑CTR and AES‑CMAC.

    A 16‑byte random IV is generated for each encryption.  The IV is
    prepended to the ciphertext so that the decryptor can recover the
    initial counter.  The CMAC is computed over the entire IV||ciphertext.
    Returns a tuple of (ciphertext_with_iv, mac).  Both values are
    binary.  The caller is responsible for converting them to hex when
    sending over the wire.
    """
    # Generate a random 16‑byte IV (initial counter value).  AES‑CTR
    # increments the counter internally for each block.
    iv = secrets.token_bytes(16)
    cipher = Cipher(algorithms.AES(enc_key), modes.CTR(iv), backend=default_backend())
    encryptor = cipher.encryptor()
    encrypted = encryptor.update(plaintext) + encryptor.finalize()
    ciphertext_with_iv = iv + encrypted
    # Compute CMAC over IV||ciphertext
    c = CMAC(algorithms.AES(mac_key), backend=default_backend())
    c.update(ciphertext_with_iv)
    mac = c.finalize()
    return ciphertext_with_iv, mac


def decrypt_and_verify(enc_key: bytes, mac_key: bytes, ciphertext_with_iv: bytes, mac: bytes) -> bytes:
    """Verify the MAC and decrypt the message encrypted by ``encrypt_and_authenticate``.

    Validates the CMAC over the combined IV and ciphertext.  The first
    16 bytes of ``ciphertext_with_iv`` are interpreted as the IV for
    AES‑CTR.  Raises ``ValueError`` if the MAC does not match.  Returns
    the plaintext otherwise.
    """
    # Verify CMAC
    c = CMAC(algorithms.AES(mac_key), backend=default_backend())
    c.update(ciphertext_with_iv)
    expected = c.finalize()
    if not hmac.compare_digest(expected, mac):
        raise ValueError("MAC verification failed")
    # Separate IV and ciphertext
    iv = ciphertext_with_iv[:16]
    encrypted = ciphertext_with_iv[16:]
    cipher = Cipher(algorithms.AES(enc_key), modes.CTR(iv), backend=default_backend())
    decryptor = cipher.decryptor()
    plaintext = decryptor.update(encrypted) + decryptor.finalize()
    return plaintext