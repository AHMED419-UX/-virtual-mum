"""Stateless Google OAuth 2.0 helper and signed token verification."""

import base64
import hashlib
import hmac
import json
import secrets
import time
from typing import Any, Protocol
from urllib.parse import urlparse

import httpx

from ..config import Settings


class GoogleOAuthClientProtocol(Protocol):
    """Protocol for exchanging authorization codes and reading verified user profile."""

    def fetch_user_profile(
        self,
        *,
        code: str,
        redirect_uri: str,
        client_id: str,
        client_secret: str,
    ) -> dict[str, Any]:
        """Exchange OAuth authorization code and return Google userinfo dict."""


class HttpxGoogleOAuthClient:
    """Production Google OAuth client calling official Google token & userinfo endpoints."""

    def fetch_user_profile(
        self,
        *,
        code: str,
        redirect_uri: str,
        client_id: str,
        client_secret: str,
    ) -> dict[str, Any]:
        with httpx.Client(timeout=15.0) as client:
            token_resp = client.post(
                "https://oauth2.googleapis.com/token",
                data={
                    "code": code,
                    "client_id": client_id,
                    "client_secret": client_secret,
                    "redirect_uri": redirect_uri,
                    "grant_type": "authorization_code",
                },
            )
            token_resp.raise_for_status()
            access_token = token_resp.json().get("access_token")
            if not access_token:
                raise ValueError("Google token response did not include access_token.")

            info_resp = client.get(
                "https://www.googleapis.com/oauth2/v3/userinfo",
                headers={"Authorization": f"Bearer {access_token}"},
            )
            info_resp.raise_for_status()
            return dict(info_resp.json())


def _b64u_encode(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _b64u_decode(token: str) -> bytes:
    padding = "=" * ((4 - len(token) % 4) % 4)
    return base64.urlsafe_b64decode(token + padding)


def sign_payload(payload: dict[str, Any], secret: str, ttl_seconds: int = 900) -> str:
    """Create an HMAC-SHA256 signed URL-safe token with expiration timestamp."""
    body = {**payload, "exp": int(time.time()) + ttl_seconds, "nonce": secrets.token_urlsafe(8)}
    raw_json = json.dumps(body, separators=(",", ":"), sort_keys=True).encode("utf-8")
    encoded = _b64u_encode(raw_json)
    sig = hmac.new(secret.encode("utf-8"), encoded.encode("ascii"), hashlib.sha256).digest()
    return f"{encoded}.{_b64u_encode(sig)}"


def verify_payload(token: str, secret: str) -> dict[str, Any] | None:
    """Verify HMAC signature and expiry of a signed token; returns None on failure."""
    try:
        encoded, sig_part = token.split(".", 1)
        expected = hmac.new(
            secret.encode("utf-8"), encoded.encode("ascii"), hashlib.sha256
        ).digest()
        provided = _b64u_decode(sig_part)
        if not hmac.compare_digest(expected, provided):
            return None
        payload = json.loads(_b64u_decode(encoded).decode("utf-8"))
        if int(payload.get("exp", 0)) < int(time.time()):
            return None
        return payload if isinstance(payload, dict) else None
    except Exception:
        return None


def sanitize_app_origin(candidate: str | None, fallback_origin: str, settings: Settings) -> str:
    """Prevent open redirects by allowing only current host, configured public URL, or localhost."""
    fallback = (settings.public_app_url or fallback_origin).rstrip("/")
    if not candidate:
        return fallback
    parsed = urlparse(candidate.strip())
    if parsed.scheme not in {"http", "https"} or not parsed.netloc:
        return fallback
    host = (parsed.hostname or "").lower()
    fallback_host = (urlparse(fallback).hostname or "").lower()
    if host == fallback_host or host in {"localhost", "127.0.0.1"} or host.endswith(".vercel.app"):
        return f"{parsed.scheme}://{parsed.netloc}"
    return fallback
