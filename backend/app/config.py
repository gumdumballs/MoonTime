"""Application settings, read from environment variables or a .env file."""
from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_prefix="MOONTIME_", extra="ignore")

    app_name: str = "MoonTime API"
    # MySQL in production, e.g. mysql+pymysql://moontime:secret@localhost:3306/moontime
    # SQLite is the zero-setup default for development and tests.
    database_url: str = "sqlite:///./moontime.db"

    jwt_secret: str = "dev-only-secret-change-me-in-production-please"
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = 60 * 24 * 7  # 7 days

    cors_origins: list[str] = ["*"]

    # Path to the trained ML model (created by `python -m app.ml.train`).
    model_path: str = str(Path(__file__).resolve().parent / "ml" / "artifacts" / "cycle_model.joblib")


@lru_cache
def get_settings() -> Settings:
    return Settings()
