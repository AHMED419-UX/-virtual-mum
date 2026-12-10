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


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings instance."""
    return Settings()
