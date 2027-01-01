from __future__ import annotations

from datetime import datetime

from sqlalchemy import (
    JSON,
    BigInteger,
    Boolean,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    LargeBinary,
    String,
    UniqueConstraint,
)
from sqlalchemy.dialects.mysql import LONGBLOB
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.database import Base
from app.core.timeutil import utcnow

LongBinary = LargeBinary().with_variant(LONGBLOB(), "mysql")


class Torrent(Base):
    __tablename__ = "torrents"
    __table_args__ = (
        Index("ix_torrents_category_discovered", "category", "discovered_at"),
        Index("ix_torrents_video_discovered", "is_video", "discovered_at"),
        Index("ix_torrents_size", "size_bytes"),
        Index("ix_torrents_popularity", "seeders", "download_count"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    info_hash: Mapped[str] = mapped_column(String(40), unique=True, nullable=False, index=True)
    name: Mapped[str] = mapped_column(String(512), nullable=False)
    category: Mapped[str] = mapped_column(String(24), nullable=False, default="other", index=True)
    extension: Mapped[str] = mapped_column(String(24), nullable=False, default="")
    size_bytes: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    file_count: Mapped[int] = mapped_column(Integer, nullable=False, default=1)
    is_video: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False, index=True)
    primary_file_index: Mapped[int | None] = mapped_column(Integer, nullable=True)

    files: Mapped[list["TorrentFile"]] = relationship(
        back_populates="torrent",
        cascade="all, delete-orphan",
        order_by="TorrentFile.file_index",
        lazy="select",
    )

    raw_info: Mapped[bytes | None] = mapped_column(LongBinary, nullable=True)
    torrent_blob: Mapped[bytes | None] = mapped_column(LongBinary, nullable=True)
    trackers: Mapped[list | None] = mapped_column(JSON, nullable=True)

    source: Mapped[str] = mapped_column(String(16), nullable=False, default="dht", index=True)
    source_ip: Mapped[str | None] = mapped_column(String(64), nullable=True)
    comment: Mapped[str | None] = mapped_column(String(512), nullable=True)
    created_by: Mapped[str | None] = mapped_column(String(128), nullable=True)
    publisher: Mapped[str | None] = mapped_column(String(255), nullable=True)
    publisher_url: Mapped[str | None] = mapped_column(String(512), nullable=True)
    published_at: Mapped[datetime | None] = mapped_column(DateTime, nullable=True)

    seeders: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    leechers: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    download_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    view_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    favorite_count: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    requests: Mapped[int] = mapped_column(Integer, nullable=False, default=1)

    discovered_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utcnow, index=True)
    last_seen_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utcnow)
    updated_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utcnow, onupdate=utcnow)


class TorrentFile(Base):
    __tablename__ = "torrent_files"
    __table_args__ = (
        UniqueConstraint("torrent_id", "file_index", name="uq_torrent_files_torrent_index"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    torrent_id: Mapped[int] = mapped_column(
        ForeignKey("torrents.id", ondelete="CASCADE"), nullable=False, index=True
    )
    file_index: Mapped[int] = mapped_column(Integer, nullable=False)
    path: Mapped[str] = mapped_column(String(1024), nullable=False)
    size_bytes: Mapped[int] = mapped_column(BigInteger, nullable=False, default=0)
    extension: Mapped[str] = mapped_column(String(24), nullable=False, default="")
    is_video: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)

    torrent: Mapped[Torrent] = relationship(back_populates="files")


class Favorite(Base):
    __tablename__ = "favorites"

    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    torrent_id: Mapped[int] = mapped_column(
        ForeignKey("torrents.id", ondelete="CASCADE"), primary_key=True, index=True
    )
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utcnow)

    torrent: Mapped[Torrent] = relationship(lazy="joined")


class UserHistory(Base):
    __tablename__ = "user_history"
    __table_args__ = (
        UniqueConstraint("user_id", "torrent_id", "action", name="uq_user_history_user_torrent_action"),
        Index("ix_user_history_user_created", "user_id", "created_at"),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    torrent_id: Mapped[int] = mapped_column(
        ForeignKey("torrents.id", ondelete="CASCADE"), nullable=False, index=True
    )
    action: Mapped[str] = mapped_column(String(16), nullable=False)  # view | download | magnet | play
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utcnow)

    torrent: Mapped[Torrent] = relationship(lazy="joined")
