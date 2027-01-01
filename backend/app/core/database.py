"""SQLAlchemy engine / session setup and schema bootstrap."""
from __future__ import annotations

import logging
from collections.abc import Generator

from sqlalchemy import create_engine, event
from sqlalchemy.orm import DeclarativeBase, Session, sessionmaker

from app.core.config import settings

logger = logging.getLogger("cansays.database")

_is_sqlite = settings.database_url.startswith("sqlite")

engine = create_engine(
    settings.database_url,
    pool_pre_ping=True,
    pool_recycle=1800,
    echo=settings.db_echo,
    future=True,
    connect_args={"check_same_thread": False} if _is_sqlite else {},
)

if settings.database_url.startswith("mysql"):
    @event.listens_for(engine, "connect")
    def _set_mysql_charset(dbapi_connection, _connection_record):  # pragma: no cover - driver hook
        cursor = dbapi_connection.cursor()
        try:
            cursor.execute("SET NAMES utf8mb4 COLLATE utf8mb4_unicode_ci")
        finally:
            cursor.close()


SessionLocal = sessionmaker(bind=engine, autocommit=False, autoflush=False, expire_on_commit=False)


class Base(DeclarativeBase):
    pass


def get_db() -> Generator[Session, None, None]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def init_db() -> None:
    """Create any missing tables. Safe to call on every process start."""
    from app import models  # noqa: F401  (register all models on Base.metadata)

    Base.metadata.create_all(bind=engine)
    logger.info("Database schema is ready (%d tables)", len(Base.metadata.tables))
