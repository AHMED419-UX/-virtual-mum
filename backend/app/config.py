"""Application configuration via environment variables."""

from functools import lru_cache
import os
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Runtime settings loaded from .env or environment variables."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    gemini_api_key: str = ""
    gemini_chat_model: str = "gemini-3.5-flash-lite"
    gemini_embedding_model: str = "gemini-embedding-001"
    sqlite_db_path: str = "./virtual_mum.db"
    database_url: str = ""
    postgres_url: str = ""
    google_places_api_key: str = ""
    google_client_id: str = ""
    google_client_secret: str = ""
    google_redirect_uri: str = ""
    oauth_state_secret: str = ""
    gmail_sender_email: str = ""
    gmail_app_password: str = ""
    public_app_url: str = ""
    vapid_private_key: str = ""
    vapid_public_key: str = ""
    support_email: str = "support@virtualmum.app"
    vapid_subject: str = "mailto:support@virtualmum.app"
    cron_secret: str = ""
    admin_api_key: str = ""
    require_user_auth: bool = True
    rate_limit_enabled: bool = True
    rate_limit_rpm: int = 90
    allow_local_fallback: bool = False

    @property
    def effective_database_url(self) -> str:
        """Return PostgreSQL connection URL if provided via DATABASE_URL or POSTGRES_URL."""
        return (
            self.database_url
            or self.postgres_url
            or os.getenv("DATABASE_URL", "")
            or os.getenv("POSTGRES_URL", "")
        ).strip()

    @property
    def effective_sqlite_path(self) -> str:
        """Use writable /tmp storage on read-only serverless runtimes like Vercel."""
        if os.getenv("VERCEL") and self.sqlite_db_path == "./virtual_mum.db":
            return "/tmp/virtual_mum.db"
        return self.sqlite_db_path

    @property
    def effective_google_client_id(self) -> str:
        """Return configured Google OAuth Client ID."""
        return (self.google_client_id or os.getenv("GOOGLE_CLIENT_ID", "")).strip()

    @property
    def effective_google_client_secret(self) -> str:
        """Return configured Google OAuth Client Secret."""
        return (
            self.google_client_secret or os.getenv("GOOGLE_CLIENT_SECRET", "")
        ).strip()

    @property
    def effective_google_redirect_uri(self) -> str:
        """Return explicit redirect URI override if configured."""
        return (self.google_redirect_uri or os.getenv("GOOGLE_REDIRECT_URI", "")).strip()

    @property
    def effective_gmail_sender(self) -> str:
        """Return configured Gmail sender address."""
        return (self.gmail_sender_email or os.getenv("GMAIL_SENDER_EMAIL", "")).strip()

    @property
    def effective_gmail_app_password(self) -> str:
        """Return Gmail App Password with spaces stripped for SMTP auth."""
        raw = self.gmail_app_password or os.getenv("GMAIL_APP_PASSWORD", "")
        return raw.replace(" ", "").strip()

    @property
    def google_oauth_configured(self) -> bool:
        """Whether Google OAuth credentials are configured."""
        return bool(self.effective_google_client_id and self.effective_google_client_secret)

    @property
    def gmail_smtp_configured(self) -> bool:
        """Whether Gmail SMTP credentials are configured."""
        return bool(self.effective_gmail_sender and self.effective_gmail_app_password)

    @property
    def effective_oauth_secret(self) -> str:
        """Signing secret for stateless OAuth state and exchange tokens."""
        secret = (
            self.oauth_state_secret
            or os.getenv("OAUTH_STATE_SECRET", "")
            or self.effective_google_client_secret
            or self.gemini_api_key
            or os.getenv("GEMINI_API_KEY", "")
        ).strip()
        return secret or "virtual-mum-dev-oauth-secret"

    @property
    def effective_vapid_private_key(self) -> str:
        """Return optional explicit VAPID private key."""
        return (self.vapid_private_key or os.getenv("VAPID_PRIVATE_KEY", "")).strip()

    @property
    def effective_vapid_public_key(self) -> str:
        """Return optional explicit VAPID public key."""
        return (self.vapid_public_key or os.getenv("VAPID_PUBLIC_KEY", "")).strip()

    @property
    def effective_cron_secret(self) -> str:
        """Return optional secret guarding cron dispatch endpoints."""
        return (self.cron_secret or os.getenv("CRON_SECRET", "")).strip()

    @property
    def effective_admin_api_key(self) -> str:
        """Return private admin key guarding analytics and directory endpoints."""
        return (
            self.admin_api_key
            or os.getenv("ADMIN_API_KEY", "")
        ).strip()


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings instance."""
    return Settings()
