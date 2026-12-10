"""Application configuration via environment variables."""

from functools import lru_cache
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
    google_places_api_key: str = ""
    allow_local_fallback: bool = False


@lru_cache
def get_settings() -> Settings:
    """Return cached application settings instance."""
    return Settings()
