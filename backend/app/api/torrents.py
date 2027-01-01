"""Torrent catalog API: search, detail, downloads, favorites, history, stats."""
from __future__ import annotations

import re
from urllib.parse import quote

from fastapi import APIRouter, Depends, Query, Response
from sqlalchemy import and_, case, delete, func, or_, select
from sqlalchemy.orm import Session, selectinload

from app.core.database import get_db
from app.core.deps import get_current_user, get_current_user_optional
from app.core.errors import APIError
from app.core.timeutil import utcnow
from app.models.crawl import CrawlerStatus
from app.models.torrent import Favorite, Torrent, TorrentFile, UserHistory
from app.models.user import User
from app.schemas.common import MessageResponse
from app.schemas.torrent import (
    CategoryOut,
    CrawlerStatusOut,
    FavoriteOut,
    FavoritesResponse,
    FavoriteToggleOut,
    HistoryOut,
    HistoryResponse,
    StatsResponse,
    TorrentDetailOut,
    TorrentFileOut,
    TorrentListResponse,
    TorrentOut,
    TrackEventRequest,
)
from app.services.catalog import (
    build_torrent_bytes,
    get_torrent,
    torrent_to_detail,
    torrent_to_out,
    upsert_history,
)
from app.services.torrent_utils import CATEGORIES, merge_trackers, normalize_info_hash

router = APIRouter(tags=["torrents"])

_SORTS = {"relevance", "newest", "oldest", "largest", "smallest", "popular", "name"}
_HEX40 = re.compile(r"^[0-9a-f]{40}$")


def _escape_like(value: str) -> str:
    return value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def _search_conditions(q: str) -> list:
    cleaned = " ".join((q or "").strip().split())
    if not cleaned:
        return []
    tokens = cleaned.split(" ")[:8]
    name_conditions = [
        Torrent.name.ilike(f"%{_escape_like(token)}%", escape="\\") for token in tokens
    ]
    name_match = and_(*name_conditions)
    lowered = cleaned.lower()
    if _HEX40.match(lowered):
        return [or_(name_match, Torrent.info_hash == lowered)]
    return [name_match]


def _order_by(sort: str, q: str):
    cleaned = " ".join((q or "").strip().split()).lower()
    if sort == "relevance":
        if cleaned:
            prefix = _escape_like(cleaned)
            score = case(
                (Torrent.info_hash == cleaned, 0),
                (func.lower(Torrent.name) == cleaned, 1),
                (Torrent.name.ilike(f"{prefix}%", escape="\\"), 2),
                else_=3,
            )
            return [score, Torrent.discovered_at.desc(), Torrent.id.desc()]
        return [Torrent.discovered_at.desc(), Torrent.id.desc()]
    if sort == "newest":
        return [Torrent.discovered_at.desc(), Torrent.id.desc()]
    if sort == "oldest":
        return [Torrent.discovered_at.asc(), Torrent.id.asc()]
    if sort == "largest":
        return [Torrent.size_bytes.desc(), Torrent.id.desc()]
    if sort == "smallest":
        return [Torrent.size_bytes.asc(), Torrent.id.asc()]
    if sort == "popular":
        return [
            Torrent.seeders.desc(),
            Torrent.download_count.desc(),
            Torrent.view_count.desc(),
            Torrent.discovered_at.desc(),
        ]
    return [Torrent.name.asc()]


@router.get("/torrents", response_model=TorrentListResponse)
def list_torrents(
    q: str | None = Query(default=None, max_length=120),
    category: str | None = Query(default=None),
    sort: str = Query(default="relevance"),
    page: int = Query(default=1, ge=1, le=10000),
    page_size: int = Query(default=20, ge=1, le=50),
    video_only: bool = Query(default=False),
    db: Session = Depends(get_db),
):
    if sort not in _SORTS:
        raise APIError(400, "INVALID_SORT", "Unsupported sort option")
    category_value = (category or "").strip().lower()
    if category_value and category_value not in CATEGORIES:
        raise APIError(400, "INVALID_CATEGORY", "Unsupported category")

    conditions = _search_conditions(q or "")
    if category_value:
        conditions.append(Torrent.category == category_value)
    if video_only:
        conditions.append(Torrent.is_video.is_(True))

    count_stmt = select(func.count(Torrent.id))
    list_stmt = select(Torrent)
    if conditions:
        count_stmt = count_stmt.where(*conditions)
        list_stmt = list_stmt.where(*conditions)

    total = int(db.scalar(count_stmt) or 0)
    items = list(
        db.scalars(
            list_stmt.order_by(*_order_by(sort, q or ""))
            .offset((page - 1) * page_size)
            .limit(page_size)
        ).all()
    )
    return TorrentListResponse(
        items=[torrent_to_out(item) for item in items],
        total=total,
        page=page,
        page_size=page_size,
        has_more=page * page_size < total,
        query=(q or "").strip() or None,
    )


@router.get("/torrents/{info_hash}", response_model=TorrentDetailOut)
def torrent_detail(
    info_hash: str,
    user: User | None = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    torrent = get_torrent(db, info_hash, with_files=True)
    if torrent is None:
        raise APIError(404, "TORRENT_NOT_FOUND", "Torrent not found")

    torrent.view_count = (torrent.view_count or 0) + 1
    is_favorite = False
    if user is not None:
        is_favorite = (
            db.scalars(
                select(Favorite).where(
                    Favorite.user_id == user.id, Favorite.torrent_id == torrent.id
                )
            ).first()
            is not None
        )
        upsert_history(db, user.id, torrent.id, "view")
    db.commit()
    return torrent_to_detail(torrent, is_favorite=is_favorite)


@router.get("/torrents/{info_hash}/files", response_model=list[TorrentFileOut])
def torrent_files(info_hash: str, db: Session = Depends(get_db)):
    torrent = get_torrent(db, info_hash, with_files=True)
    if torrent is None:
        raise APIError(404, "TORRENT_NOT_FOUND", "Torrent not found")
    return [
        TorrentFileOut(
            file_index=f.file_index,
            path=f.path,
            size_bytes=f.size_bytes,
            extension=f.extension or "",
            is_video=bool(f.is_video),
        )
        for f in torrent.files
    ]


@router.get("/torrents/{info_hash}/torrent")
def download_torrent(
    info_hash: str,
    user: User | None = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    torrent = get_torrent(db, info_hash)
    if torrent is None:
        raise APIError(404, "TORRENT_NOT_FOUND", "Torrent not found")
    blob = build_torrent_bytes(torrent)
    if not blob:
        raise APIError(404, "TORRENT_FILE_UNAVAILABLE", "This torrent has no downloadable metadata yet")

    torrent.download_count = (torrent.download_count or 0) + 1
    if user is not None:
        upsert_history(db, user.id, torrent.id, "download")
    db.commit()

    ascii_name = re.sub(r"[^A-Za-z0-9._-]+", "_", torrent.name).strip("._-")[:80] or torrent.info_hash[:12]
    filename = f"{ascii_name}.torrent"
    headers = {
        "Content-Disposition": f"attachment; filename=\"{filename}\"; filename*=UTF-8''{quote(filename)}",
        "Cache-Control": "no-store",
        "X-Content-Type-Options": "nosniff",
    }
    return Response(content=blob, media_type="application/x-bittorrent", headers=headers)


@router.post("/torrents/{info_hash}/track", response_model=MessageResponse)
def track_event(
    info_hash: str,
    payload: TrackEventRequest,
    user: User | None = Depends(get_current_user_optional),
    db: Session = Depends(get_db),
):
    torrent = get_torrent(db, info_hash)
    if torrent is None:
        raise APIError(404, "TORRENT_NOT_FOUND", "Torrent not found")
    if user is not None:
        upsert_history(db, user.id, torrent.id, payload.action)
        db.commit()
    return MessageResponse(message="Tracked", code="TRACKED")


# ------------------------------------------------------------------ favorites
@router.get("/favorites", response_model=FavoritesResponse)
def list_favorites(
    page: int = Query(default=1, ge=1, le=10000),
    page_size: int = Query(default=20, ge=1, le=50),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    base_conditions = [Favorite.user_id == user.id]
    total = int(db.scalar(select(func.count(Favorite.torrent_id)).where(*base_conditions)) or 0)
    rows = db.scalars(
        select(Favorite)
        .where(*base_conditions)
        .order_by(Favorite.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    ).all()
    return FavoritesResponse(
        items=[FavoriteOut(created_at=row.created_at, torrent=torrent_to_out(row.torrent)) for row in rows],
        total=total,
    )


@router.post("/favorites/{info_hash}", response_model=FavoriteToggleOut)
def add_favorite(
    info_hash: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    torrent = get_torrent(db, info_hash)
    if torrent is None:
        raise APIError(404, "TORRENT_NOT_FOUND", "Torrent not found")
    existing = db.get(Favorite, (user.id, torrent.id))
    if existing is None:
        db.add(Favorite(user_id=user.id, torrent_id=torrent.id, created_at=utcnow()))
        torrent.favorite_count = (torrent.favorite_count or 0) + 1
        db.commit()
    return FavoriteToggleOut(is_favorite=True, favorite_count=torrent.favorite_count or 0)


@router.delete("/favorites/{info_hash}", response_model=FavoriteToggleOut)
def remove_favorite(
    info_hash: str,
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    torrent = get_torrent(db, info_hash)
    if torrent is None:
        raise APIError(404, "TORRENT_NOT_FOUND", "Torrent not found")
    existing = db.get(Favorite, (user.id, torrent.id))
    if existing is not None:
        db.delete(existing)
        torrent.favorite_count = max(0, (torrent.favorite_count or 0) - 1)
        db.commit()
    return FavoriteToggleOut(is_favorite=False, favorite_count=torrent.favorite_count or 0)


# -------------------------------------------------------------------- history
@router.get("/history", response_model=HistoryResponse)
def list_history(
    action: str | None = Query(default=None),
    page: int = Query(default=1, ge=1, le=1000),
    page_size: int = Query(default=30, ge=1, le=50),
    user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
):
    conditions = [UserHistory.user_id == user.id]
    if action:
        if action not in {"view", "download", "magnet", "play"}:
            raise APIError(400, "INVALID_ACTION", "Unsupported history action")
        conditions.append(UserHistory.action == action)
    total = int(db.scalar(select(func.count(UserHistory.id)).where(*conditions)) or 0)
    rows = db.scalars(
        select(UserHistory)
        .where(*conditions)
        .order_by(UserHistory.created_at.desc())
        .offset((page - 1) * page_size)
        .limit(page_size)
    ).all()
    return HistoryResponse(
        items=[
            HistoryOut(action=row.action, created_at=row.created_at, torrent=torrent_to_out(row.torrent))
            for row in rows
        ],
        total=total,
    )


@router.delete("/history", response_model=MessageResponse)
def clear_history(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    db.execute(delete(UserHistory).where(UserHistory.user_id == user.id))
    db.commit()
    return MessageResponse(message="History cleared", code="HISTORY_CLEARED")


# ------------------------------------------------------------------ meta data
def _crawler_status(db: Session) -> CrawlerStatusOut:
    row = db.get(CrawlerStatus, 1)
    if row is None:
        return CrawlerStatusOut()
    heartbeat_fresh = False
    if row.last_heartbeat_at is not None:
        heartbeat_fresh = (utcnow() - row.last_heartbeat_at).total_seconds() <= 30
    return CrawlerStatusOut(
        running=bool(row.running and heartbeat_fresh),
        started_at=row.started_at,
        last_heartbeat_at=row.last_heartbeat_at,
        nodes_count=row.nodes_count or 0,
        queue_size=row.queue_size or 0,
        metadata_pending=row.metadata_pending or 0,
        total_requests=row.total_requests or 0,
        valid_requests=row.valid_requests or 0,
        new_hashes=row.new_hashes or 0,
        metadata_ok=row.metadata_ok or 0,
        metadata_failed=row.metadata_failed or 0,
        bind_port=row.bind_port or 6881,
    )


def _category_counts(db: Session) -> list[CategoryOut]:
    rows = db.execute(
        select(Torrent.category, func.count(Torrent.id)).group_by(Torrent.category)
    ).all()
    counts = {str(name): int(count) for name, count in rows}
    return [CategoryOut(name=name, count=counts.get(name, 0)) for name in CATEGORIES]


@router.get("/categories", response_model=list[CategoryOut])
def categories(db: Session = Depends(get_db)):
    return _category_counts(db)


@router.get("/stats", response_model=StatsResponse)
def stats(db: Session = Depends(get_db)):
    total, total_size, total_files = db.execute(
        select(
            func.count(Torrent.id),
            func.coalesce(func.sum(Torrent.size_bytes), 0),
            func.coalesce(func.sum(Torrent.file_count), 0),
        )
    ).one()
    video_total = int(
        db.scalar(select(func.count(Torrent.id)).where(Torrent.is_video.is_(True))) or 0
    )
    return StatsResponse(
        total_torrents=int(total or 0),
        video_torrents=video_total,
        total_size_bytes=int(total_size or 0),
        total_files=int(total_files or 0),
        categories=_category_counts(db),
        crawler=_crawler_status(db),
    )


@router.get("/crawler/status", response_model=CrawlerStatusOut)
def crawler_status(db: Session = Depends(get_db)):
    return _crawler_status(db)
