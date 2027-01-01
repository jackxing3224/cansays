"""Catalog helpers shared by API routers, crawler and scripts."""
from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.core.timeutil import utcnow
from app.models.torrent import Torrent, UserHistory
from app.schemas.torrent import TorrentDetailOut, TorrentFileOut, TorrentOut
from app.services.torrent_utils import (
    build_magnet,
    build_torrent_blob,
    merge_trackers,
    normalize_info_hash,
)


def get_torrent(
    db: Session, info_hash: str, *, with_files: bool = False, for_update: bool = False
) -> Torrent | None:
    normalized = normalize_info_hash(info_hash)
    if len(normalized) != 40:
        return None
    stmt = select(Torrent).where(Torrent.info_hash == normalized)
    if with_files:
        stmt = stmt.options(selectinload(Torrent.files))
    if for_update:
        stmt = stmt.with_for_update()
    return db.scalars(stmt).first()


def torrent_trackers(torrent: Torrent) -> list[str]:
    return merge_trackers(torrent.trackers or [], include_defaults=True)


def torrent_to_out(torrent: Torrent) -> TorrentOut:
    trackers = torrent_trackers(torrent)
    has_torrent = bool(torrent.torrent_blob or torrent.raw_info)
    return TorrentOut(
        id=torrent.id,
        info_hash=torrent.info_hash,
        name=torrent.name,
        category=torrent.category,
        extension=torrent.extension or "",
        size_bytes=torrent.size_bytes or 0,
        file_count=torrent.file_count or 0,
        is_video=bool(torrent.is_video),
        primary_file_index=torrent.primary_file_index,
        magnet=build_magnet(torrent.info_hash, torrent.name, trackers),
        has_torrent=has_torrent,
        can_stream=bool(torrent.is_video and torrent.primary_file_index is not None and torrent.raw_info),
        seeders=torrent.seeders or 0,
        leechers=torrent.leechers or 0,
        download_count=torrent.download_count or 0,
        view_count=torrent.view_count or 0,
        favorite_count=torrent.favorite_count or 0,
        source=torrent.source or "dht",
        is_demo=torrent.source == "demo",
        published_at=torrent.published_at,
        discovered_at=torrent.discovered_at,
        last_seen_at=torrent.last_seen_at,
    )


def torrent_to_detail(torrent: Torrent, *, is_favorite: bool = False) -> TorrentDetailOut:
    base = torrent_to_out(torrent).model_dump()
    files = [
        TorrentFileOut(
            file_index=f.file_index,
            path=f.path,
            size_bytes=f.size_bytes,
            extension=f.extension or "",
            is_video=bool(f.is_video),
        )
        for f in (torrent.files or [])
    ]
    return TorrentDetailOut(
        **base,
        files=files,
        trackers=torrent_trackers(torrent),
        comment=torrent.comment,
        created_by=torrent.created_by,
        publisher=torrent.publisher,
        publisher_url=torrent.publisher_url,
        is_favorite=is_favorite,
    )


def build_torrent_bytes(torrent: Torrent) -> bytes | None:
    if torrent.torrent_blob:
        return torrent.torrent_blob
    if torrent.raw_info:
        return build_torrent_blob(
            torrent.raw_info,
            torrent.trackers or [],
            comment=torrent.comment,
            created_by=torrent.created_by,
            publisher=torrent.publisher,
        )
    return None


def upsert_history(db: Session, user_id: int, torrent_id: int, action: str) -> None:
    now = utcnow()
    row = db.scalars(
        select(UserHistory).where(
            UserHistory.user_id == user_id,
            UserHistory.torrent_id == torrent_id,
            UserHistory.action == action,
        )
    ).first()
    if row is None:
        db.add(UserHistory(user_id=user_id, torrent_id=torrent_id, action=action, created_at=now))
    else:
        row.created_at = now
