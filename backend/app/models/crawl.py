from __future__ import annotations

from datetime import date, datetime

from sqlalchemy import BigInteger, Boolean, Date, DateTime, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.core.database import Base
from app.core.timeutil import utcnow


class CrawlerStat(Base):
    """Daily aggregated crawler counters (UTC date)."""

    __tablename__ = "crawler_stats"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    date: Mapped[date] = mapped_column(Date, nullable=False, unique=True, index=True)
    total_requests: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    valid_requests: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    new_hashes: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    metadata_ok: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    metadata_failed: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    updated_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utcnow, onupdate=utcnow)


class CrawlerStatus(Base):
    """Single-row live heartbeat shared between crawler process and API."""

    __tablename__ = "crawler_status"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, default=1)
    running: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    started_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    last_heartbeat_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)
    nodes_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    queue_size: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    metadata_pending: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    total_requests: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    valid_requests: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    new_hashes: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    metadata_ok: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    metadata_failed: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    bind_port: Mapped[int] = mapped_column(Integer, nullable=False, default=6881)
    version: Mapped[str] = mapped_column(String(32), nullable=False, default="1.0")
    updated_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utcnow, onupdate=utcnow)
