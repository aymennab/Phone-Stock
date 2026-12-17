from collections.abc import Generator

from sqlalchemy import create_engine
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from .settings import get_settings


class Base(DeclarativeBase):
    pass


def _engine_url(url: str) -> str:
    # `postgresql://` from common deployment environments should use psycopg 3.
    return url.replace("postgresql://", "postgresql+psycopg://", 1)


def make_engine(url: str | None = None):
    resolved = _engine_url(url or get_settings().database_url)
    options = {"check_same_thread": False} if resolved.startswith("sqlite") else {}
    return create_engine(resolved, pool_pre_ping=True, connect_args=options)


engine = make_engine()
SessionFactory = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)


async def get_db() -> Generator[Session, None, None]:
    session = SessionFactory()
    try:
        yield session
    finally:
        session.close()
