"""Pure-Python RFC 8291 Web Push (aes128gcm) + VAPID ES256 delivery using cryptography."""

import base64
import json
import os
import struct
import time
from typing import Any, Protocol
from urllib.parse import urlparse

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
import httpx


def _b64u_encode(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _b64u_decode(val: str) -> bytes:
    clean = val.strip()
    padding = "=" * ((4 - len(clean) % 4) % 4)
    return base64.urlsafe_b64decode(clean + padding)


def generate_vapid_keypair() -> tuple[str, str]:
    """Generate a URL-safe base64 ECDSA P-256 (private, public) VAPID keypair."""
    priv = ec.generate_private_key(ec.SECP256R1())
    priv_bytes = priv.private_numbers().private_value.to_bytes(32, "big")
    pub_bytes = priv.public_key().public_bytes(
        serialization.Encoding.X962,
        serialization.PublicFormat.UncompressedPoint,
    )
    return _b64u_encode(priv_bytes), _b64u_encode(pub_bytes)


def _load_private_key(priv_b64: str) -> ec.EllipticCurvePrivateKey:
    priv_int = int.from_bytes(_b64u_decode(priv_b64), "big")
    return ec.derive_private_key(priv_int, ec.SECP256R1())


def build_vapid_jwt(
    *,
    audience: str,
    subject: str,
    private_key_b64: str,
    ttl_seconds: int = 12 * 3600,
) -> str:
    """Sign an ES256 VAPID authorization JWT."""
    header = _b64u_encode(
        json.dumps({"typ": "JWT", "alg": "ES256"}, separators=(",", ":")).encode("utf-8")
    )
    claims = _b64u_encode(
        json.dumps(
            {
                "aud": audience,
                "exp": int(time.time()) + ttl_seconds,
                "sub": subject,
            },
            separators=(",", ":"),
        ).encode("utf-8")
    )
    signing_input = f"{header}.{claims}".encode("ascii")
    priv = _load_private_key(private_key_b64)
    der_sig = priv.sign(signing_input, ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der_sig)
    raw_sig = r.to_bytes(32, "big") + s.to_bytes(32, "big")
    return f"{header}.{claims}.{_b64u_encode(raw_sig)}"


def encrypt_web_push_payload(
    *,
    payload_bytes: bytes,
    ua_public_b64: str,
    auth_secret_b64: str,
) -> bytes:
    """Encrypt Web Push payload following RFC 8291 (aes128gcm content encoding)."""
    ua_pub_bytes = _b64u_decode(ua_public_b64)
    auth_secret = _b64u_decode(auth_secret_b64)
    ua_pub = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), ua_pub_bytes)

    as_priv = ec.generate_private_key(ec.SECP256R1())
    as_pub_bytes = as_priv.public_key().public_bytes(
        serialization.Encoding.X962,
        serialization.PublicFormat.UncompressedPoint,
    )
    shared_secret = as_priv.exchange(ec.ECDH(), ua_pub)
    salt = os.urandom(16)

    key_info = b"WebPush: info\x00" + ua_pub_bytes + as_pub_bytes
    ikm = HKDF(
        algorithm=hashes.SHA256(),
        length=32,
        salt=auth_secret,
        info=key_info,
    ).derive(shared_secret)

    cek = HKDF(
        algorithm=hashes.SHA256(),
        length=16,
        salt=salt,
        info=b"Content-Encoding: aes128gcm\x00",
    ).derive(ikm)
    nonce = HKDF(
        algorithm=hashes.SHA256(),
        length=12,
        salt=salt,
        info=b"Content-Encoding: nonce\x00",
    ).derive(ikm)

    ciphertext = AESGCM(cek).encrypt(nonce, payload_bytes + b"\x02", None)
    header = salt + struct.pack(">I", 4096) + bytes([len(as_pub_bytes)]) + as_pub_bytes
    return header + ciphertext


class PushTransportProtocol(Protocol):
    """Protocol allowing unit tests to capture Web Push HTTP calls without network."""

    def post(
        self, url: str, *, content: bytes, headers: dict[str, str]
    ) -> int:
        """Send encrypted Web Push request and return HTTP status code."""


class HttpxPushTransport:
    """Default synchronous httpx Web Push transport."""

    def post(self, url: str, *, content: bytes, headers: dict[str, str]) -> int:
        with httpx.Client(timeout=10.0) as client:
            resp = client.post(url, content=content, headers=headers)
            return resp.status_code


class WebPushService:
    """Manages VAPID keypair persistence and encrypted Web Push notification delivery."""

    def __init__(
        self,
        *,
        private_key_b64: str,
        public_key_b64: str,
        subject: str = "mailto:dfknsdfndslfjwqwp@gmail.com",
        transport: PushTransportProtocol | None = None,
    ) -> None:
        self.private_key_b64 = private_key_b64
        self.public_key_b64 = public_key_b64
        self.subject = subject
        self.transport: PushTransportProtocol = transport or HttpxPushTransport()

    def send_notification(
        self,
        *,
        subscription: dict[str, Any],
        title: str,
        body: str,
        url: str = "/",
        tag: str = "virtual-mum-reminder",
    ) -> dict[str, Any]:
        endpoint = str(subscription["endpoint"])
        parsed = urlparse(endpoint)
        audience = f"{parsed.scheme}://{parsed.netloc}"
        payload = json.dumps(
            {
                "title": title,
                "body": body,
                "url": url,
                "tag": tag,
            },
            ensure_ascii=False,
        ).encode("utf-8")

        encrypted = encrypt_web_push_payload(
            payload_bytes=payload,
            ua_public_b64=str(subscription["p256dh"]),
            auth_secret_b64=str(subscription["auth"]),
        )
        jwt = build_vapid_jwt(
            audience=audience,
            subject=self.subject,
            private_key_b64=self.private_key_b64,
        )
        headers = {
            "Authorization": f"vapid t={jwt}, k={self.public_key_b64}",
            "Content-Encoding": "aes128gcm",
            "Content-Type": "application/octet-stream",
            "TTL": "86400",
            "Urgency": "high",
        }
        try:
            status = self.transport.post(endpoint, content=encrypted, headers=headers)
            return {
                "sent": 200 <= status < 300,
                "status_code": status,
                "gone": status in (404, 410),
                "endpoint": endpoint,
            }
        except Exception as exc:
            return {
                "sent": False,
                "status_code": 0,
                "gone": False,
                "error": str(exc),
                "endpoint": endpoint,
            }
