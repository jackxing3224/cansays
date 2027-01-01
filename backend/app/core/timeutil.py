"""Time helpers. All database timestamps are stored as naive UTC."""
from __future__ import annotations

from datetime import datetime, timezone


def utcnow() -> datetime:
    """Return current UTC time as a naive datetime (MySQL DATETIME friendly)."""
    return datetime.now(timezone.utc).replace(tzinfo=None)


def to_utc(dt: datetime | None) -> datetime | None:
    """Attach UTC tzinfo to a naive datetime coming from the database."""
    if dt is None:
        return None
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def iso_utc(dt: datetime | None) -> str | None:
    aware = to_utc(dt)
    if aware is None:
        return None
    return aware.isoformat().replace("+00:00", "Z")


def timestamp_or_none(value) -> datetime | None:
    """Convert a unix timestamp to naive UTC datetime, ignoring invalid values."""
    try:
        ts = float(value)
    except (TypeError, ValueError):
        return None
    if ts <= 0 or ts > 4102444800:  # year 2100 guard against garbage metadata
        return None
    try:
        return datetime.fromtimestamp(ts, tz=timezone.utc).replace(tzinfo=None)
    except (OverflowError, OSError, ValueError):
        return None
