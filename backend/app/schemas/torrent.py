from __future__ import annotations

from typing import Literal

from pydantic import BaseModel, Field

from app.schemas.auth import UserOut
from app.schemas.common import APIModel, UTCDateTime

SortOption = Literal["relevance", "newest", "oldest", "largest", "smallest", "popular", "name"]


class TorrentFileOut(APIModel):
    file_index: int
    path: str
    size_bytes: int
    extension: str
    is_video: bool


class TorrentOut(BaseModel):
    id: int
    info_hash: str
    name: str
    category: str
    extension: str
    size_bytes: int
    file_count: int
    is_video: bool
    primary_file_index: int | None = None
    magnet: str
    has_torrent: bool = False
    can_stream: bool = False
    seeders: int = 0
    leechers: int = 0
    download_count: int = 0
    view_count: int = 0
    favorite_count: int = 0
    source: str = "dht"
    is_demo: bool = False
    published_at: UTCDateTime | None = None
    discovered_at: UTCDateTime
    last_seen_at: UTCDateTime | None = None


class TorrentDetailOut(TorrentOut):
    files: list[TorrentFileOut] = Field(default_factory=list)
    trackers: list[str] = Field(default_factory=list)
    comment: str | None = None
    created_by: str | None = None
    publisher: str | None = None
    publisher_url: str | None = None
    is_favorite: bool = False


class TorrentListResponse(BaseModel):
    items: list[TorrentOut]
    total: int
    page: int
    page_size: int
    has_more: bool
    query: str | None = None


class FavoriteOut(BaseModel):
    created_at: UTCDateTime
    torrent: TorrentOut


class FavoritesResponse(BaseModel):
    items: list[FavoriteOut]
    total: int


class FavoriteToggleOut(BaseModel):
    is_favorite: bool
    favorite_count: int


class HistoryOut(BaseModel):
    action: str
    created_at: UTCDateTime
    torrent: TorrentOut


class HistoryResponse(BaseModel):
    items: list[HistoryOut]
    total: int


class CategoryOut(BaseModel):
    name: str
    count: int


class CrawlerStatusOut(BaseModel):
    running: bool = False
    started_at: UTCDateTime | None = None
    last_heartbeat_at: UTCDateTime | None = None
    nodes_count: int = 0
    queue_size: int = 0
    metadata_pending: int = 0
    total_requests: int = 0
    valid_requests: int = 0
    new_hashes: int = 0
    metadata_ok: int = 0
    metadata_failed: int = 0
    bind_port: int = 6881


class StatsResponse(BaseModel):
    total_torrents: int
    video_torrents: int
    total_size_bytes: int
    total_files: int
    categories: list[CategoryOut]
    crawler: CrawlerStatusOut


class MeResponse(BaseModel):
    user: UserOut
    favorite_count: int
    history_count: int


class TrackEventRequest(BaseModel):
    action: Literal["download", "magnet", "play"]


class StreamStatusOut(BaseModel):
    info_hash: str
    file_index: int
    file_name: str
    engine: str
    state: str  # starting | buffering | downloading | ready | error | stopped
    progress: float = 0.0
    downloaded_bytes: int = 0
    total_bytes: int = 0
    download_rate: int = 0
    peers: int = 0
    message: str | None = None
    active: bool = True
