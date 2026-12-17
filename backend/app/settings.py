import os
from dataclasses import dataclass
from functools import lru_cache
from pathlib import Path


@dataclass(frozen=True)
class Settings:
    database_url: str
    token_secret: str
    bootstrap_code: str
    image_root: Path
    backup_root: Path
    access_token_minutes: int
    refresh_token_days: int
    max_image_bytes: int


@lru_cache
def get_settings() -> Settings:
    return Settings(
        database_url=os.getenv("DATABASE_URL", "sqlite:///./phonestock-dev.sqlite3"),
        token_secret=os.getenv("TOKEN_SECRET", ""),
        bootstrap_code=os.getenv("BOOTSTRAP_CODE", ""),
        image_root=Path(os.getenv("IMAGE_ROOT", "./data/images")),
        backup_root=Path(os.getenv("BACKUP_ROOT", "./data/backups")),
        access_token_minutes=int(os.getenv("ACCESS_TOKEN_MINUTES", "15")),
        refresh_token_days=int(os.getenv("REFRESH_TOKEN_DAYS", "30")),
        max_image_bytes=int(os.getenv("MAX_IMAGE_BYTES", str(12 * 1024 * 1024))),
    )
