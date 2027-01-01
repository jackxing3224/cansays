"""Persist parsed torrent metadata into the catalog."""
from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.timeutil import utcnow
from app.crawler.parser import ParsedTorrent
from app.models.torrent import Torrent, TorrentFile
from app.services.torrent_utils import build_torrent_blob, merge_trackers


def store_parsed_torrent(
    db: Session,
    parsed: ParsedTorrent,
    *,
    source: str = "dht",
    source_ip: str | None = None,
    replace: bool = False,
) -> tuple[Torrent, bool]:
    """Insert (or refresh) a torrent and its files. Returns (torrent, created).

    The caller is responsible for committing the session.
    """
    now = utcnow()
    trackers = merge_trackers(parsed.trackers or [], include_defaults=True)
    blob = build_torrent_blob(
        parsed.raw_info,
        trackers,
        comment=parsed.comment,
        created_by=parsed.created_by,
        publisher=parsed.publisher,
    )

    existing = db.scalars(select(Torrent).where(Torrent.info_hash == parsed.info_hash)).first()
    if existing is not None and not replace:
        existing.last_seen_at = now
        existing.requests = (existing.requests or 0) + 1
        if source_ip and not existing.source_ip:
            existing.source_ip = source_ip
        return existing, False

    if existing is not None and replace:
        torrent = existing
        torrent.name = parsed.name
        torrent.category = parsed.category
        torrent.extension = parsed.extension
        torrent.size_bytes = parsed.size_bytes
        torrent.file_count = parsed.file_count
        torrent.is_video = parsed.is_video
        torrent.primary_file_index = parsed.primary_file_index
        torrent.raw_info = parsed.raw_info
        torrent.torrent_blob = blob
        torrent.trackers = trackers
        torrent.source = source
        torrent.source_ip = source_ip
        torrent.comment = parsed.comment
        torrent.created_by = parsed.created_by
        torrent.publisher = parsed.publisher
        torrent.publisher_url = parsed.publisher_url
        torrent.published_at = parsed.published_at  # type: ignore[assignment]
        torrent.last_seen_at = now
        torrent.updated_at = now
        torrent.files.clear()
        db.flush()
        for item in parsed.files:
            torrent.files.append(
                TorrentFile(
                    file_index=item["file_index"],
                    path=item["path"],
                    size_bytes=item["size_bytes"],
                    extension=item["extension"],
                    is_video=item["is_video"],
                )
            )
        return torrent, False

    torrent = Torrent(
        info_hash=parsed.info_hash,
        name=parsed.name,
        category=parsed.category,
        extension=parsed.extension,
        size_bytes=parsed.size_bytes,
        file_count=parsed.file_count,
        is_video=parsed.is_video,
        primary_file_index=parsed.primary_file_index,
        raw_info=parsed.raw_info,
        torrent_blob=blob,
        trackers=trackers,
        source=source,
        source_ip=source_ip,
        comment=parsed.comment,
        created_by=parsed.created_by,
        publisher=parsed.publisher,
        publisher_url=parsed.publisher_url,
        published_at=parsed.published_at,  # type: ignore[arg-type]
        seeders=0,
        leechers=0,
        download_count=0,
        view_count=0,
        favorite_count=0,
        requests=1,
        discovered_at=now,
        last_seen_at=now,
        updated_at=now,
    )
    torrent.files = [
        TorrentFile(
            file_index=item["file_index"],
            path=item["path"],
            size_bytes=item["size_bytes"],
            extension=item["extension"],
            is_video=item["is_video"],
        )
        for item in parsed.files
    ]
    db.add(torrent)
    db.flush()
    return torrent, True
