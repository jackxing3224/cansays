"""High level streaming coordinator: engine selection, sessions, status."""
from __future__ import annotations

import logging
import shutil
import threading
import time
from dataclasses import dataclass
from pathlib import Path

from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.errors import APIError
from app.crawler.parser import MetadataParseError, parse_torrent_metadata
from app.models.torrent import Torrent
from app.schemas.torrent import StreamStatusOut
from app.services.catalog import get_torrent
from app.services.native_stream import (
    NativeStreamSession,
    StreamError,
    StreamTimeoutError,
    StreamUnavailableError,
    TorrentLayout,
)
from app.services.torrent_utils import get_category

logger = logging.getLogger("cansays.stream")


@dataclass
class StreamTarget:
    torrent: Torrent
    layout: TorrentLayout
    file_index: int
    file_name: str
    file_size: int


class StreamManager:
    def __init__(self) -> None:
        self._lock = threading.RLock()
        self._sessions: dict[tuple[str, int], object] = {}
        self.engine_name = self._select_engine()
        self.storage_root: Path = settings.stream_storage_path
        self.storage_root.mkdir(parents=True, exist_ok=True)

    @staticmethod
    def _select_engine() -> str:
        configured = settings.stream_engine
        if configured == "disabled":
            return "disabled"
        if configured in ("auto", "libtorrent"):
            try:
                from app.services import libtorrent_stream

                if libtorrent_stream.is_available():
                    return "libtorrent"
            except Exception:
                logger.debug("libtorrent engine unavailable", exc_info=True)
            if configured == "libtorrent":
                logger.warning("STREAM_ENGINE=libtorrent is unavailable; falling back to native engine")
        return "native"

    # ---------------------------------------------------------------- target
    def resolve_target(
        self,
        db: Session,
        info_hash: str,
        file_index: int | None,
        *,
        kind: str = "media",  # "media" = video/audio streaming, "video" = video only, "any" = download
    ) -> StreamTarget:
        torrent = get_torrent(db, info_hash, with_files=True)
        if torrent is None:
            raise APIError(404, "TORRENT_NOT_FOUND", "Torrent not found")
        if not torrent.raw_info:
            raise APIError(409, "STREAM_NOT_READY", "Torrent metadata is not available for streaming")
        if kind == "video" and not torrent.is_video:
            raise APIError(400, "NOT_PLAYABLE", "This torrent does not contain a playable video")
        try:
            layout = TorrentLayout.from_raw_info(torrent.info_hash, torrent.raw_info, torrent.trackers or [])
        except (MetadataParseError, StreamError) as exc:
            raise APIError(422, "STREAM_METADATA_INVALID", f"Invalid torrent metadata: {exc}") from exc

        if file_index is None:
            file_index = torrent.primary_file_index
        if file_index is None and layout.files:
            # Direct downloads may omit the index: fall back to the largest file.
            largest = max(layout.files, key=lambda f: int(f["size_bytes"]))
            file_index = int(largest["file_index"])
        if file_index is None:
            raise APIError(400, "NOT_PLAYABLE", "No playable media file is available")
        file_index = int(file_index)
        db_file = next((f for f in torrent.files if f.file_index == file_index), None)
        if db_file is None:
            raise APIError(404, "FILE_NOT_FOUND", "File index not found in this torrent")
        layout_file = next((f for f in layout.files if int(f["file_index"]) == file_index), None)
        if layout_file is None:
            raise APIError(404, "FILE_NOT_FOUND", "File index not found in torrent metadata")
        extension = layout_file["path"].rsplit(".", 1)[-1].lower() if "." in layout_file["path"] else ""
        category = get_category(extension)
        if kind == "video" and not (db_file.is_video or category == "video"):
            raise APIError(400, "NOT_PLAYABLE", "Only video files can be streamed")
        if kind == "media" and category not in ("video", "audio") and not db_file.is_video:
            raise APIError(400, "NOT_PLAYABLE", "Only video or audio files can be streamed")
        size = int(layout_file["size_bytes"])
        if size <= 0:
            raise APIError(400, "NOT_PLAYABLE", "This media file is empty")
        if size > max(1, settings.stream_max_file_size_mb) * 1024 * 1024:
            raise APIError(
                400,
                "FILE_TOO_LARGE",
                "This file exceeds the download size limit" if kind == "any" else "This media file exceeds the streaming size limit",
            )
        return StreamTarget(
            torrent=torrent,
            layout=layout,
            file_index=file_index,
            file_name=str(layout_file["path"]),
            file_size=size,
        )

    # -------------------------------------------------------------- sessions
    def _cleanup_locked(self) -> None:
        stale = [key for key, session in self._sessions.items() if getattr(session, "stopped", False) and getattr(session, "active_streams", 0) == 0]
        for key in stale:
            self._sessions.pop(key, None)

    def _dispose_locked(self, key: tuple[str, int], session) -> None:
        try:
            session.stop()
            session.join(timeout=1.5)
        except Exception:
            pass
        self._sessions.pop(key, None)
        info_hash = key[0]
        if not any(other_key[0] == info_hash for other_key in self._sessions):
            directory = self.storage_root / info_hash[:2] / info_hash
            # Only remove caches for sessions we intentionally evict; resume caches are
            # cleaned lazily the next time storage is rotated.
            if getattr(session, "evict_cache", True):
                shutil.rmtree(directory, ignore_errors=True)

    def get_session(self, target: StreamTarget):
        if self.engine_name == "disabled":
            raise APIError(503, "STREAM_DISABLED", "Video streaming is disabled on this server")
        key = (target.torrent.info_hash, target.file_index)
        with self._lock:
            self._cleanup_locked()
            existing = self._sessions.get(key)
            if existing is not None and not getattr(existing, "stopped", False):
                return existing
            if existing is not None:
                self._sessions.pop(key, None)

            if len(self._sessions) >= max(1, settings.stream_max_concurrent):
                idle = [
                    (k, s)
                    for k, s in self._sessions.items()
                    if getattr(s, "active_streams", 0) == 0
                ]
                if not idle:
                    raise APIError(
                        429,
                        "TOO_MANY_STREAMS",
                        "Too many videos are streaming right now, please try again shortly",
                    )
                idle.sort(key=lambda item: getattr(item[1], "last_access", 0.0))
                victim_key, victim = idle[0]
                self._dispose_locked(victim_key, victim)

            try:
                if self.engine_name == "libtorrent":
                    from app.services.libtorrent_stream import LibtorrentStreamSession

                    session = LibtorrentStreamSession(
                        target.layout,
                        target.file_index,
                        self.storage_root,
                        extra_peers=settings.extra_peer_list,
                        piece_wait_timeout=settings.stream_piece_wait_timeout,
                        idle_timeout=settings.stream_idle_timeout,
                    )
                else:
                    session = NativeStreamSession(
                        target.layout,
                        target.file_index,
                        self.storage_root,
                        extra_peers=settings.extra_peer_list,
                        piece_wait_timeout=settings.stream_piece_wait_timeout,
                        idle_timeout=settings.stream_idle_timeout,
                        peer_connect_timeout=settings.stream_peer_connect_timeout,
                        piece_timeout=settings.stream_piece_timeout,
                        max_peer_attempts=settings.stream_max_peer_attempts,
                    )
            except StreamUnavailableError as exc:
                raise APIError(503, exc.code, exc.message) from exc
            except Exception as exc:
                logger.exception("failed to create stream session")
                raise APIError(503, "STREAM_UNAVAILABLE", f"Unable to start streaming: {exc}") from exc
            self._sessions[key] = session
            logger.info(
                "Stream session started: engine=%s hash=%s file=%s (%s)",
                self.engine_name, target.torrent.info_hash[:12], target.file_index, target.file_name,
            )
            return session

    def wait_ready(self, session, start: int, timeout: float | None = None) -> None:
        try:
            session.wait_ready(start, timeout=timeout or settings.stream_piece_wait_timeout)
        except StreamTimeoutError as exc:
            raise APIError(504, "STREAM_TIMEOUT", exc.message) from exc
        except StreamUnavailableError as exc:
            raise APIError(503, exc.code, exc.message) from exc
        except StreamError as exc:
            status = 503 if exc.code in ("STREAM_STOPPED", "STREAM_UNAVAILABLE") else 502
            raise APIError(status, exc.code, exc.message) from exc

    # ----------------------------------------------------------------- status
    def status(self, db: Session, info_hash: str, file_index: int | None) -> StreamStatusOut:
        target = self.resolve_target(db, info_hash, file_index)
        key = (target.torrent.info_hash, target.file_index)
        with self._lock:
            self._cleanup_locked()
            session = self._sessions.get(key)
            if session is not None and getattr(session, "stopped", False):
                session = None
        if session is None:
            return StreamStatusOut(
                info_hash=target.torrent.info_hash,
                file_index=target.file_index,
                file_name=target.file_name,
                engine=self.engine_name,
                state="idle",
                progress=0.0,
                downloaded_bytes=0,
                total_bytes=target.file_size,
                active=False,
            )
        status = session.status()
        return StreamStatusOut(
            info_hash=target.torrent.info_hash,
            file_index=target.file_index,
            file_name=target.file_name,
            engine=status.get("engine", self.engine_name),
            state=status.get("state", "buffering"),
            progress=float(status.get("progress", 0.0)),
            downloaded_bytes=int(status.get("downloaded_bytes", 0)),
            total_bytes=int(status.get("total_bytes", target.file_size)),
            download_rate=int(status.get("download_rate", 0)),
            peers=int(status.get("peers", 0)),
            message=status.get("message"),
            active=bool(status.get("active", False)),
        )

    def active_sessions_count(self) -> int:
        with self._lock:
            return sum(1 for s in self._sessions.values() if not getattr(s, "stopped", False))

    def shutdown(self) -> None:
        with self._lock:
            sessions = list(self._sessions.values())
            self._sessions.clear()
        for session in sessions:
            try:
                session.stop()
                session.join(timeout=1.5)
            except Exception:
                pass


stream_manager = StreamManager()
