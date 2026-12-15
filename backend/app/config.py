"""Application settings and persistent key management."""

from __future__ import annotations

import os
import secrets
from pathlib import Path
from cryptography.fernet import Fernet
from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

BACKEND_DIR = Path(__file__).resolve().parent.parent
DEFAULT_DATA_DIR = BACKEND_DIR / "data"


def _load_or_create_key(path: Path, generator) -> str:
    """Read a persisted key file or generate and save one atomically."""
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        existing = path.read_text(encoding="utf-8").strip()
        if existing:
            return existing
    value = generator()
    tmp_path = path.with_suffix(".tmp")
    tmp_path.write_text(value, encoding="utf-8")
    os.replace(tmp_path, path)
    return value


class Settings(BaseSettings):
    """Environment-driven settings with deterministic local fallbacks."""

    model_config = SettingsConfigDict(
        env_file=".env",
        env_file_encoding="utf-8",
        extra="ignore",
    )

    DATABASE_URL: str = "sqlite:///./data/schedule.db"
    SNAPSHOTS_DIR: str = "./data/snapshots"
    SECRET_KEY: str = ""
    FERNET_KEY: str = ""
    ADMIN_EMAIL: str = "admin@schedule.local"
    ADMIN_PASSWORD: str = "Admin@123456"
    ACCESS_TOKEN_EXPIRE_MINUTES: int = 43200
    GOOGLE_CLIENT_ID: str = ""
    GOOGLE_CLIENT_SECRET: str = ""
    ANDROID_CERT_SHA256: str = (
        "38:D1:7E:CB:AD:73:16:FD:33:C7:30:2E:E0:69:E2:32:"
        "AB:BF:30:D5:EC:57:0E:F1:4C:31:01:81:B2:20:52:E2"
    )

    @model_validator(mode="after")
    def _ensure_keys_and_dirs(self) -> "Settings":
        DEFAULT_DATA_DIR.mkdir(parents=True, exist_ok=True)
        Path(self.SNAPSHOTS_DIR).mkdir(parents=True, exist_ok=True)

        if not self.SECRET_KEY:
            self.SECRET_KEY = _load_or_create_key(
                DEFAULT_DATA_DIR / ".secret_key",
                lambda: secrets.token_urlsafe(48),
            )

        if not self.FERNET_KEY:
            self.FERNET_KEY = _load_or_create_key(
                DEFAULT_DATA_DIR / ".fernet_key",
                lambda: Fernet.generate_key().decode("ascii"),
            )

        return self


settings = Settings()
