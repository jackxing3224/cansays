"""Optional libtorrent-backed streaming engine.

Used automatically on Linux when the ``libtorrent`` package is importable.
libtorrent provides full DHT, tracker, uTP, encryption and PEX support, which
makes public-swarm streaming much more reliable in production. The HTTP layer
and status interface are identical to the pure-Python native engine.
"""
from __future__ import annotations

import ipaddress
import logging
import os
import shutil
import sys
import threading
import time
from pathlib import Path
from typing import Iterator

from app.core.config import settings
from app.services.native_stream import (
    StreamError,
    StreamTimeoutError,
    StreamUnavailableError,
    TorrentLayout,
)
from app.services.torrent_utils import build_torrent_blob

logger = logging.getLogger("cansays.stream.libtorrent")

try:  # pragma: no cover - platform dependent
    import libtorrent as lt  # type: ignore
except Exception:  # pragma: no cover
    lt = None  # type: ignore


def is_available() -> bool:
    """Return True when libtorrent can reasonably be used on this platform."""
    if lt is None:
        return False
    # The Windows wheels currently available crash inside session construction
    # on some builds; the native engine is used there instead.
    return sys.platform.startswith("linux")


class LibtorrentStreamSession:
    """Streams one torrent file through a dedicated libtorrent session."""

    def __init__(
        self,
        layout: TorrentLayout,
        file_index: int,
        storage_root: Path,
        *,
        extra_peers: tuple[tuple[str, int], ...] | list[tuple[str, int]] = (),
        piece_wait_timeout: float = 45.0,
        idle_timeout: float = 1200.0,
        cache_limit_bytes: int | None = None,
    ) -> None:
        if lt is None or not is_available():
            raise StreamUnavailableError("libtorrent engine is not available")
        self.layout = layout
        self.file_index = int(file_index)
        file_info = layout.get_file(self.file_index)
        self.file_path: str = file_info["path"]
        self.file_size: int = int(file_info["size_bytes"])
        self.torrent_offset: int = int(file_info["torrent_offset"])
        if self.file_size <= 0:
            raise StreamUnavailableError("This file is empty")
        self.piece_wait_timeout = piece_wait_timeout
        self.idle_timeout = idle_timeout

        self.directory = storage_root / layout.info_hash[:2] / layout.info_hash / f"libtorrent-{self.file_index}"
        self.save_dir = self.directory / "data"
        self.save_dir.mkdir(parents=True, exist_ok=True)
        torrent_path = self.directory / "source.torrent"
        torrent_path.write_bytes(
            build_torrent_blob(layout.raw_info, layout.trackers, created_by="Cansays")
        )

        self._lock = threading.RLock()
        self._stop = threading.Event()
        self._active_streams = 0
        self._last_access = time.monotonic()
        self._closed = False
        self._error: tuple[str, str] | None = None
        self._peers = 0

        try:
            self._ti = lt.torrent_info(str(torrent_path))
            listen = "0.0.0.0:0"
            session_settings = {
                "listen_interfaces": listen,
                "enable_dht": True,
                "dht_bootstrap_nodes": ",".join(
                    f"{host}:{port}" for host, port in settings.bootstrap_node_list
                ),
                "enable_lsd": False,
                "enable_upnp": False,
                "enable_natpmp": False,
                "allow_multiple_connections_per_ip": True,
                "download_rate_limit": int(settings.stream_download_rate_limit),
                "upload_rate_limit": int(settings.stream_upload_rate_limit),
                "active_downloads": -1,
                "active_seeds": -1,
                "active_limit": -1,
                "active_checking": -1,
                "connections_limit": 200,
                "piece_timeout": 20,
                "request_timeout": 30,
                "user_agent": "Cansays/1.0",
                "ssrf_mitigation": True,
                "alert_mask": int(lt.alert.category_t.status_notification)
                | int(lt.alert.category_t.error_notification),
            }
            self._session = lt.session(session_settings)
            params = lt.add_torrent_params()
            params.ti = self._ti
            params.save_path = str(self.save_dir)
            self._handle = self._session.add_torrent(params)

            # Only download the requested file (boundary pieces are handled by libtorrent).
            try:
                count = self._ti.num_files()
                self._handle.prioritize_files([0] * count)
                self._handle.file_priority(self.file_index, 7)
            except Exception:
                logger.debug("could not restrict file priorities", exc_info=True)
            try:
                self._handle.set_sequential_download(True)
            except Exception:
                logger.debug("could not enable sequential download", exc_info=True)
            for peer in extra_peers:
                try:
                    self._handle.connect_peer((str(peer[0]), int(peer[1])))
                except Exception:
                    continue
        except Exception as exc:
            self._closed = True
            raise StreamUnavailableError(f"Unable to start libtorrent session: {exc}") from exc

        file_storage = self._ti.files()
        relative = file_storage.file_path(self.file_index)
        self._file_candidates = [
            self.save_dir / relative,
            self.save_dir / self._ti.name() / relative,
            self.save_dir / self.file_path,
        ]

    # ---------------------------------------------------------------- helpers
    @property
    def true_file_path(self) -> Path | None:
        for candidate in self._file_candidates:
            try:
                if candidate.is_file():
                    return candidate
            except OSError:
                continue
        return None

    def _computed_piece(self, file_offset: int) -> int:
        return (self.torrent_offset + file_offset) // self.layout.piece_length

    def _drain_alerts(self) -> None:
        try:
            alerts = self._session.pop_alerts()
        except Exception:
            return
        for alert in alerts:
            try:
                if isinstance(alert, lt.file_error_alert):
                    self._error = ("STREAM_STORAGE_ERROR", alert.message())
                elif isinstance(alert, lt.torrent_error_alert):
                    self._error = ("STREAM_ERROR", alert.message())
            except Exception:
                continue

    def _torrent_status(self):
        try:
            return self._handle.status()
        except Exception:
            return None

    def _progress_bytes(self) -> int:
        try:
            progress = self._handle.file_progress()
            if progress and self.file_index < len(progress):
                return int(progress[self.file_index])
        except Exception:
            pass
        return 0

    def _prioritise(self, offset: int) -> None:
        try:
            piece = self._computed_piece(offset)
            self._handle.set_piece_deadline(piece, 0, lt.deadline_flags_t.alert_when_available)
            next_piece = piece + 1
            if next_piece < self.layout.piece_count:
                self._handle.set_piece_deadline(
                    next_piece, 250, lt.deadline_flags_t.alert_when_available
                )
        except Exception:
            logger.debug("set_piece_deadline failed", exc_info=True)

    def _wait_piece(self, piece: int, timeout: float, label_offset: int | None = None) -> None:
        deadline = time.monotonic() + max(0.5, timeout)
        if label_offset is not None:
            self._prioritise(label_offset)
        while not self._stop.is_set():
            self._drain_alerts()
            if self._error is not None:
                raise StreamError(*self._error)
            try:
                if self._handle.have_piece(piece):
                    return
            except Exception:
                pass
            status = self._torrent_status()
            if status is not None:
                try:
                    self._peers = int(status.num_peers)
                except Exception:
                    self._peers = 0
            if time.monotonic() >= deadline:
                raise StreamTimeoutError("Timed out while buffering video data from torrent peers")
            time.sleep(0.15)
        raise StreamError("STREAM_STOPPED", "Stream session stopped")

    # ---------------------------------------------------------------- reading
    def wait_ready(self, offset: int, timeout: float | None = None) -> None:
        offset = max(0, min(offset, self.file_size - 1))
        timeout = self.piece_wait_timeout if timeout is None else timeout
        self._active_streams += 1
        self._last_access = time.monotonic()
        try:
            self._wait_piece(self._computed_piece(offset), timeout, label_offset=offset)
        finally:
            self._active_streams -= 1
            self._last_access = time.monotonic()

    def iter_range(self, start: int, length: int, chunk_size: int = 64 * 1024) -> Iterator[bytes]:
        if start < 0 or length <= 0 or start + length > self.file_size:
            raise StreamError("RANGE_NOT_SATISFIABLE", "Requested byte range is outside the file")
        self._active_streams += 1
        self._last_access = time.monotonic()
        end = start + length
        cursor = start
        try:
            while cursor < end:
                piece = self._computed_piece(cursor)
                piece_end = (piece + 1) * self.layout.piece_length
                absolute = self.torrent_offset + cursor
                step = max(1, min(chunk_size, end - cursor, piece_end - absolute))
                if not self._handle.have_piece(piece):
                    self._wait_piece(piece, self.piece_wait_timeout, label_offset=cursor)
                path = self.true_file_path
                data: bytes | None = None
                if path is not None:
                    try:
                        with path.open("rb") as handle:
                            handle.seek(cursor)
                            candidate = handle.read(step)
                        if len(candidate) == step:
                            data = candidate
                    except OSError:
                        data = None
                if data is None:
                    # File may not be flushed yet even though the piece is marked complete.
                    time.sleep(0.15)
                    continue
                self._last_access = time.monotonic()
                cursor += len(data)
                yield data
        finally:
            self._active_streams -= 1
            self._last_access = time.monotonic()

    # ----------------------------------------------------------------- status
    def status(self) -> dict:
        self._drain_alerts()
        status = self._torrent_status()
        peers = 0
        download_rate = 0
        if status is not None:
            try:
                peers = int(status.num_peers)
            except Exception:
                peers = self._peers
            try:
                download_rate = int(status.download_rate)
            except Exception:
                download_rate = 0
        self._peers = peers
        downloaded = self._progress_bytes()
        progress = round(min(1.0, downloaded / self.file_size), 4) if self.file_size else 0.0
        if self._error is not None:
            state = "error"
        elif self._stop.is_set():
            state = "stopped"
        elif downloaded >= self.file_size:
            state = "ready"
        elif peers > 0:
            state = "downloading"
        else:
            state = "buffering"
        message = self._error[1] if self._error else ("waiting_peers" if state == "buffering" else None)
        return {
            "engine": "libtorrent",
            "state": state,
            "progress": progress,
            "downloaded_bytes": downloaded,
            "total_bytes": self.file_size,
            "download_rate": download_rate,
            "peers": peers,
            "discovered_peers": peers,
            "message": message,
            "active": not self._stop.is_set(),
            "file_name": self.file_path,
            "file_index": self.file_index,
            "info_hash": self.layout.info_hash,
        }

    @property
    def active_streams(self) -> int:
        return self._active_streams

    @property
    def stopped(self) -> bool:
        return self._closed or self._stop.is_set()

    def stop(self) -> None:
        if self._stop.is_set():
            return
        self._stop.set()
        self._closed = True
        try:
            self._handle.clear_piece_deadlines()
        except Exception:
            pass
        try:
            self._session.remove_torrent(self._handle)
        except Exception:
            pass
        try:
            self._session.abort()
        except Exception:
            pass
        self._session = None  # type: ignore[assignment]

    def join(self, timeout: float = 3.0) -> None:
        return None
