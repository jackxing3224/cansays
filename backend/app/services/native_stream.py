"""Pure-Python BitTorrent peer streaming engine (no native dependency).

Design goals:
* download only the pieces overlapping the requested video file, in order;
* serve HTTP byte ranges from a bounded on-disk piece cache;
* no libtorrent binary required (works in any Python 3.11+ environment).

Peer discovery uses HTTP/UDP trackers plus optional operator-configured peers
(``STREAM_EXTRA_PEERS``). On Linux/Docker production deployments the optional
libtorrent engine can be selected via ``STREAM_ENGINE=libtorrent`` for full DHT,
uTP and encryption support.
"""
from __future__ import annotations

import hashlib
import ipaddress
import logging
import os
import queue
import random
import secrets
import socket
import struct
import threading
import time
import urllib.parse
import urllib.request
from collections import OrderedDict, deque
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterable, Iterator

from app.core.config import settings
from app.crawler.bencode import BencodeError, decode
from app.crawler.parser import MetadataParseError, parse_torrent_metadata
from app.services.torrent_utils import merge_trackers

logger = logging.getLogger("cansays.stream.native")

PSTR = b"BitTorrent protocol"
BLOCK_SIZE = 16384
MAX_REQUESTS = 12
MAX_MESSAGE_SIZE = 128 * 1024
STREAM_PEER_ID = b"-CS1000-" + secrets.token_bytes(12)


# ----------------------------------------------------------------- exceptions
class StreamError(RuntimeError):
    def __init__(self, code: str, message: str) -> None:
        super().__init__(message)
        self.code = code
        self.message = message


class StreamTimeoutError(StreamError):
    def __init__(self, message: str) -> None:
        super().__init__("STREAM_TIMEOUT", message)


class StreamUnavailableError(StreamError):
    def __init__(self, message: str) -> None:
        super().__init__("STREAM_UNAVAILABLE", message)


class PeerProtocolError(RuntimeError):
    pass


# -------------------------------------------------------------------- layout
@dataclass
class TorrentLayout:
    info_hash: str
    name: str
    raw_info: bytes
    piece_length: int
    piece_hashes: bytes
    files: list[dict]
    total_length: int
    trackers: list[str]

    @property
    def piece_count(self) -> int:
        return len(self.piece_hashes) // 20

    @classmethod
    def from_raw_info(cls, info_hash: str, raw_info: bytes, trackers: Iterable[str] | None) -> "TorrentLayout":
        parsed = parse_torrent_metadata(raw_info, expected_info_hash=info_hash)
        files: list[dict] = []
        offset = 0
        for item in parsed.files:
            files.append(
                {
                    "file_index": item["file_index"],
                    "path": item["path"],
                    "size_bytes": item["size_bytes"],
                    "torrent_offset": offset,
                }
            )
            offset += item["size_bytes"]
        return cls(
            info_hash=parsed.info_hash,
            name=parsed.name,
            raw_info=raw_info,
            piece_length=parsed.piece_length,
            piece_hashes=parsed.piece_hashes,
            files=files,
            total_length=offset,
            trackers=merge_trackers(list(parsed.trackers or []) + list(trackers or []), include_defaults=True),
        )

    def piece_size(self, piece_index: int) -> int:
        start = piece_index * self.piece_length
        return max(0, min(self.piece_length, self.total_length - start))

    def get_file(self, file_index: int) -> dict:
        for item in self.files:
            if int(item["file_index"]) == int(file_index):
                return item
        raise StreamError("FILE_NOT_FOUND", "File not found in torrent metadata")


def _message(message_id: int, payload: bytes = b"") -> bytes:
    return struct.pack(">IB", 1 + len(payload), message_id) + payload


# --------------------------------------------------------------- peer protocol
class PeerConnection:
    """One TCP BitTorrent peer connection speaking the classic peer wire protocol."""

    def __init__(self, ip: str, port: int, info_hash: bytes, *, connect_timeout: float = 6.0) -> None:
        self.ip = ip
        self.port = int(port)
        self.info_hash = info_hash
        self.sock: socket.socket | None = None
        self.bitfield: bytes | None = None
        self.have: set[int] = set()
        self.have_all = False
        self.have_none = False
        self.peer_choking = True
        self.connected = False
        self._connect(connect_timeout)

    def _connect(self, timeout: float) -> None:
        sock = socket.create_connection((self.ip, self.port), timeout=timeout)
        try:
            sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            self.sock = sock
            deadline = time.monotonic() + max(4.0, timeout)
            reserved = bytes(8)
            handshake = bytes([len(PSTR)]) + PSTR + reserved + self.info_hash + STREAM_PEER_ID
            sock.sendall(handshake)
            remote = self._recv_exact(68, deadline)
            if remote[0] != 19 or remote[1:20] != PSTR:
                raise PeerProtocolError("invalid BitTorrent handshake")
            if remote[28:48] != self.info_hash:
                raise PeerProtocolError("peer info_hash mismatch")
            self.connected = True
            # Interested + unchoke (being generous costs nothing for a leeching streamer).
            sock.sendall(_message(2) + _message(1))
        except Exception:
            try:
                sock.close()
            except OSError:
                pass
            self.sock = None
            raise

    # ------------------------------------------------------------- socket I/O
    def _recv_exact(self, size: int, deadline: float) -> bytes:
        assert self.sock is not None
        chunks = bytearray()
        while len(chunks) < size:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("peer timed out")
            self.sock.settimeout(min(1.0, remaining))
            try:
                chunk = self.sock.recv(size - len(chunks))
            except socket.timeout:
                continue
            if not chunk:
                raise PeerProtocolError("peer closed connection")
            chunks.extend(chunk)
        return bytes(chunks)

    def _read_message(self, deadline: float) -> tuple[int | None, bytes] | None:
        """Read one message. Returns None on socket timeout before deadline expiry."""
        assert self.sock is not None
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("peer timed out")
        try:
            self.sock.settimeout(min(0.5, remaining))
            header = bytearray()
            while len(header) < 4:
                chunk = self.sock.recv(4 - len(header))
                if not chunk:
                    raise PeerProtocolError("peer closed connection")
                header.extend(chunk)
        except socket.timeout:
            return None
        (length,) = struct.unpack(">I", header)
        if length == 0:
            return (None, b"")
        if length > MAX_MESSAGE_SIZE:
            raise PeerProtocolError("peer message too large")
        body = self._recv_exact(length, deadline)
        return body[0], body[1:]

    def _apply_peer_state(self, message_id: int, payload: bytes) -> None:
        if message_id == 0:
            self.peer_choking = True
        elif message_id == 1:
            self.peer_choking = False
        elif message_id == 4 and len(payload) >= 4:
            self.have.add(struct.unpack(">I", payload[:4])[0])
        elif message_id == 5:
            self.bitfield = payload
        elif message_id == 14:
            self.have_all = True
        elif message_id == 15:
            self.have_none = True

    def has_piece(self, piece_index: int) -> bool:
        if self.have_all:
            return True
        if self.have_none:
            return False
        if self.bitfield is not None:
            byte_index = piece_index // 8
            if byte_index >= len(self.bitfield):
                return False
            return bool(self.bitfield[byte_index] & (0x80 >> (piece_index % 8)))
        return piece_index in self.have or True  # unknown bitfield: optimistic

    def _wait_unchoked(self, deadline: float) -> None:
        while self.peer_choking:
            if time.monotonic() >= deadline:
                raise PeerProtocolError("peer did not unchoke us")
            item = self._read_message(deadline)
            if item is None:
                continue
            message_id, payload = item
            if message_id is None:
                continue
            self._apply_peer_state(message_id, payload)

    def download_piece(self, piece_index: int, piece_len: int, *, timeout: float) -> bytes:
        if self.sock is None:
            raise PeerProtocolError("connection closed")
        if piece_len <= 0:
            raise PeerProtocolError("empty piece")
        if piece_len > 32 * 1024 * 1024:
            raise PeerProtocolError("piece too large for native streamer")
        deadline = time.monotonic() + max(5.0, timeout)
        if self.peer_choking:
            self._wait_unchoked(min(deadline, time.monotonic() + 10.0))
        if not self.has_piece(piece_index):
            raise PeerProtocolError("peer does not have piece")

        buffer = bytearray(piece_len)
        blocks = [(begin, min(BLOCK_SIZE, piece_len - begin)) for begin in range(0, piece_len, BLOCK_SIZE)]
        next_index = 0
        pending: dict[int, int] = {}

        while next_index < len(blocks) or pending:
            while len(pending) < MAX_REQUESTS and next_index < len(blocks):
                begin, length = blocks[next_index]
                self.sock.sendall(struct.pack(">IBIII", 13, 6, piece_index, begin, length))
                pending[begin] = length
                next_index += 1

            item = self._read_message(deadline)
            if item is None:
                continue
            message_id, payload = item
            if message_id is None:
                continue
            if message_id == 7:  # piece
                if len(payload) < 8:
                    raise PeerProtocolError("malformed piece message")
                index, begin = struct.unpack(">II", payload[:8])
                data = payload[8:]
                if index != piece_index:
                    continue
                expected = pending.get(begin)
                if expected is None or len(data) != expected:
                    raise PeerProtocolError("unexpected block")
                buffer[begin : begin + len(data)] = data
                pending.pop(begin, None)
            elif message_id == 0:
                self.peer_choking = True
                raise PeerProtocolError("peer choked us")
            elif message_id == 16:
                raise PeerProtocolError("peer rejected request")
            else:
                self._apply_peer_state(message_id, payload)

        return bytes(buffer)

    def close(self) -> None:
        self.connected = False
        if self.sock is not None:
            try:
                self.sock.close()
            except OSError:
                pass
            self.sock = None


# ------------------------------------------------------------- peer discovery
def _is_public_host(host: str) -> bool:
    try:
        infos = socket.getaddrinfo(host, None, socket.AF_INET, socket.SOCK_STREAM)
    except OSError:
        return False
    for info in infos:
        try:
            if not ipaddress.IPv4Address(info[4][0]).is_global:
                return False
        except ValueError:
            return False
    return bool(infos)


def _parse_compact_peers(blob: bytes) -> list[tuple[str, int]]:
    peers: list[tuple[str, int]] = []
    for offset in range(0, len(blob) - (len(blob) % 6), 6):
        ip = socket.inet_ntoa(blob[offset : offset + 4])
        (port,) = struct.unpack(">H", blob[offset + 4 : offset + 6])
        if 0 < port < 65536 and _is_public_ip(ip):
            peers.append((ip, port))
    return peers


def _is_public_ip(ip: str) -> bool:
    try:
        return ipaddress.ip_address(ip).is_global
    except ValueError:
        return False


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):  # noqa: D401
        return None


def _discover_http(
    url: str, info_hash: bytes, peer_id: bytes, port: int, *, timeout: float = 4.5, allow_private: bool = False
) -> list[tuple[str, int]]:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme not in ("http", "https") or not parsed.hostname:
        return []
    if not allow_private and not _is_public_host(parsed.hostname):
        return []
    params = {
        "info_hash": info_hash,
        "peer_id": peer_id,
        "port": str(port),
        "uploaded": "0",
        "downloaded": "0",
        "left": "1",
        "compact": "1",
        "numwant": "80",
        "event": "started",
    }
    query_parts: list[str] = []
    for key, value in params.items():
        if isinstance(value, bytes):
            query_parts.append(f"{key}={urllib.parse.quote_from_bytes(value, safe='')}")
        else:
            query_parts.append(f"{key}={urllib.parse.quote(value, safe='')}")
    separator = "&" if parsed.query else "?"
    target = url + separator + "&".join(query_parts)
    request = urllib.request.Request(
        target,
        headers={"User-Agent": "Cansays/1.0", "Accept-Encoding": "identity"},
        method="GET",
    )
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), _NoRedirect())
    try:
        with opener.open(request, timeout=timeout) as response:
            if response.status != 200:
                return []
            raw = response.read(1024 * 1024)
    except Exception:
        return []
    try:
        data = decode(raw)
    except BencodeError:
        return []
    if not isinstance(data, dict) or b"failure reason" in data:
        return []
    peers: list[tuple[str, int]] = []
    compact = data.get(b"peers")
    if isinstance(compact, bytes):
        peers.extend(_parse_compact_peers(compact))
    elif isinstance(compact, list):
        for item in compact[:200]:
            if not isinstance(item, dict):
                continue
            ip_raw = item.get(b"ip")
            ip = ip_raw.decode("ascii", "ignore") if isinstance(ip_raw, bytes) else str(ip_raw or "")
            port_raw = item.get(b"port")
            if isinstance(port_raw, int) and 0 < port_raw < 65536 and (allow_private or _is_public_ip(ip)):
                try:
                    ipaddress.ip_address(ip)
                    peers.append((ip, port_raw))
                except ValueError:
                    continue
    return peers


def _discover_udp(
    url: str, info_hash: bytes, peer_id: bytes, port: int, *, timeout: float = 2.5, allow_private: bool = False
) -> list[tuple[str, int]]:
    parsed = urllib.parse.urlparse(url)
    if parsed.scheme != "udp" or not parsed.hostname or not parsed.port:
        return []
    if not allow_private and not _is_public_host(parsed.hostname):
        return []
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.settimeout(timeout)
    try:
        try:
            addr = (socket.gethostbyname(parsed.hostname), parsed.port)
        except OSError:
            return []
        txid = random.getrandbits(32)
        sock.sendto(struct.pack(">QII", 0x41727101980, 0, txid), addr)
        response, _ = sock.recvfrom(2048)
        if len(response) < 16:
            return []
        action, resp_txid, connection_id = struct.unpack(">IIQ", response[:16])
        if action != 0 or resp_txid != txid:
            return []
        txid = random.getrandbits(32)
        key = random.getrandbits(32)
        request = struct.pack(
            ">QII20s20sQQQIIIiH",
            connection_id,
            1,
            txid,
            info_hash,
            peer_id,
            0,  # downloaded
            1,  # left
            0,  # uploaded
            2,  # started
            0,  # ip
            key,
            -1,  # num_want
            port,
        )
        sock.sendto(request, addr)
        response, _ = sock.recvfrom(4096)
        if len(response) < 20:
            return []
        action, resp_txid = struct.unpack(">II", response[:8])
        if action != 1 or resp_txid != txid:
            return []
        compact = response[20:]
        return _parse_compact_peers(compact) if not allow_private else _parse_compact_peers_any(compact)
    except (OSError, struct.error):
        return []
    finally:
        try:
            sock.close()
        except OSError:
            pass


def _parse_compact_peers_any(blob: bytes) -> list[tuple[str, int]]:
    peers: list[tuple[str, int]] = []
    for offset in range(0, len(blob) - (len(blob) % 6), 6):
        ip = socket.inet_ntoa(blob[offset : offset + 4])
        (port,) = struct.unpack(">H", blob[offset + 4 : offset + 6])
        if 0 < port < 65536:
            peers.append((ip, port))
    return peers


def discover_peers(
    trackers: Iterable[str],
    info_hash: bytes,
    peer_id: bytes,
    *,
    port: int = 6881,
    timeout: float = 4.5,
    allow_private: bool = False,
) -> list[tuple[str, int]]:
    """Query all trackers concurrently and merge discovered peers (deduplicated)."""
    tracker_list = [t for t in trackers if isinstance(t, str)][:24]
    if not tracker_list:
        return []

    def _one(tracker: str) -> list[tuple[str, int]]:
        scheme = urllib.parse.urlparse(tracker).scheme.lower()
        try:
            if scheme in ("http", "https"):
                return _discover_http(
                    tracker, info_hash, peer_id, port, timeout=timeout, allow_private=allow_private
                )
            if scheme == "udp":
                return _discover_udp(
                    tracker, info_hash, peer_id, port, timeout=min(timeout, 3.0), allow_private=allow_private
                )
        except Exception:
            return []
        return []

    found: list[tuple[str, int]] = []
    seen: set[tuple[str, int]] = set()
    executor = ThreadPoolExecutor(max_workers=min(12, len(tracker_list)), thread_name_prefix="tracker")
    try:
        futures = [executor.submit(_one, tracker) for tracker in tracker_list]
        end = time.monotonic() + timeout + 1.0
        for future in futures:
            remaining = max(0.0, end - time.monotonic())
            try:
                peers = future.result(timeout=remaining)
            except Exception:
                continue
            for peer in peers:
                if peer not in seen:
                    seen.add(peer)
                    found.append(peer)
    finally:
        executor.shutdown(wait=False, cancel_futures=True)
    return found


# --------------------------------------------------------------- stream session
@dataclass
class _RangeState:
    token: int
    pieces: list[int]
    pos: int = 0
    created_at: float = field(default_factory=time.monotonic)


class NativeStreamSession:
    """Downloads the pieces of one file sequentially into a bounded disk cache."""

    PREFETCH_PIECES = 6

    def __init__(
        self,
        layout: TorrentLayout,
        file_index: int,
        storage_root: Path,
        *,
        extra_peers: Iterable[tuple[str, int]] = (),
        piece_wait_timeout: float = 45.0,
        idle_timeout: float = 1200.0,
        cache_limit_bytes: int | None = None,
        peer_connect_timeout: float = 6.0,
        piece_timeout: float = 25.0,
        max_peer_attempts: int = 24,
    ) -> None:
        self.layout = layout
        self.file_index = int(file_index)
        file_info = layout.get_file(self.file_index)
        self.file_path: str = file_info["path"]
        self.file_size: int = int(file_info["size_bytes"])
        self.torrent_offset: int = int(file_info["torrent_offset"])
        if self.file_size <= 0:
            raise StreamUnavailableError("This file is empty")
        pl = layout.piece_length
        self.first_piece = self.torrent_offset // pl
        self.last_piece = (self.torrent_offset + self.file_size - 1) // pl
        self.needed_pieces = list(range(self.first_piece, self.last_piece + 1))
        if len(layout.piece_hashes) // 20 <= self.last_piece:
            raise StreamUnavailableError("Torrent piece table is incomplete")

        self.piece_wait_timeout = piece_wait_timeout
        self.idle_timeout = idle_timeout
        if cache_limit_bytes is None:
            cache_limit_bytes = max(64, settings.stream_cache_limit_mb) * 1024 * 1024
        self.cache_limit_bytes = max(16 * 1024 * 1024, int(cache_limit_bytes))
        self.peer_connect_timeout = peer_connect_timeout
        self.piece_timeout = piece_timeout
        self.max_peer_attempts = max(1, max_peer_attempts)

        self.directory = storage_root / layout.info_hash[:2] / layout.info_hash
        self.pieces_dir = self.directory / "pieces"
        self.pieces_dir.mkdir(parents=True, exist_ok=True)

        self._lock = threading.RLock()
        self._cv = threading.Condition(self._lock)
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None
        self._have: set[int] = set()
        self._cached_bytes = 0
        self._ranges: "OrderedDict[int, _RangeState]" = OrderedDict()
        self._next_token = 1
        self._error: tuple[str, str] | None = None
        self._fatal = False
        self._last_access = time.monotonic()
        self._created_at = time.monotonic()
        self._last_data_at: float | None = None
        self._rate_window: deque[tuple[float, int]] = deque()
        self._downloaded_pieces = 0
        self._downloaded_bytes_total = 0
        self._peers_connected = 0
        self._last_peer_message = "waiting_peers"

        # Peer bookkeeping
        self._candidates: "OrderedDict[tuple[str, int], None]" = OrderedDict()
        self._failed_until: dict[tuple[str, int], float] = {}
        for peer in extra_peers:
            self._candidates[(str(peer[0]), int(peer[1]))] = None
        self._discovery_running = False
        self._last_discovery = 0.0
        self._connection: PeerConnection | None = None
        self._connection_peer: tuple[str, int] | None = None

        self._load_existing_cache()
        self._thread = threading.Thread(
            target=self._run, name=f"native-stream-{layout.info_hash[:8]}-{self.file_index}", daemon=True
        )
        self._thread.start()

    # -------------------------------------------------------------- cache init
    def _piece_file(self, piece_index: int) -> Path:
        return self.pieces_dir / f"{piece_index}.piece"

    def _expected_hash(self, piece_index: int) -> bytes:
        return self.layout.piece_hashes[piece_index * 20 : (piece_index + 1) * 20]

    def _load_existing_cache(self) -> None:
        for piece_index in self.needed_pieces:
            path = self._piece_file(piece_index)
            if not path.is_file():
                continue
            size = self.layout.piece_size(piece_index)
            try:
                if path.stat().st_size != size:
                    path.unlink(missing_ok=True)
                    continue
                data = path.read_bytes()
            except OSError:
                continue
            if hashlib.sha1(data).digest() == self._expected_hash(piece_index):
                self._have.add(piece_index)
                self._cached_bytes += size
            else:
                try:
                    path.unlink(missing_ok=True)
                except OSError:
                    pass

    # ----------------------------------------------------------------- helpers
    def touch(self) -> None:
        with self._lock:
            self._last_access = time.monotonic()

    def _pieces_for_byte_range(self, start: int, length: int) -> list[int]:
        if length <= 0:
            return []
        pl = self.layout.piece_length
        first = (self.torrent_offset + start) // pl
        last = (self.torrent_offset + start + length - 1) // pl
        return list(range(first, last + 1))

    def register_range(self, start: int, length: int) -> tuple[int, list[int]]:
        pieces = self._pieces_for_byte_range(start, length)
        with self._lock:
            self._next_token += 1
            token = self._next_token
            self._ranges[token] = _RangeState(token=token, pieces=pieces)
            self._last_access = time.monotonic()
            self._cv.notify_all()
        return token, pieces

    def release_range(self, token: int) -> None:
        with self._lock:
            self._ranges.pop(token, None)
            self._last_access = time.monotonic()
            self._cv.notify_all()

    # ------------------------------------------------------------ public reads
    def wait_ready(self, offset: int, timeout: float | None = None) -> None:
        """Block until the piece containing ``offset`` is cached (or raise)."""
        timeout = self.piece_wait_timeout if timeout is None else timeout
        pieces = self._pieces_for_byte_range(max(0, min(offset, self.file_size - 1)), 1)
        if not pieces:
            return
        piece_index = pieces[0]
        token, _ = self.register_range(max(0, min(offset, self.file_size - 1)), 1)
        try:
            self._wait_for_pieces([piece_index], timeout)
        finally:
            self.release_range(token)

    def _wait_for_pieces(self, pieces: list[int], timeout: float) -> None:
        deadline = time.monotonic() + max(0.5, timeout)
        with self._cv:
            for piece_index in pieces:
                while piece_index not in self._have:
                    if self._error is not None:
                        raise StreamError(*self._error)
                    if self._stop.is_set():
                        raise StreamError("STREAM_STOPPED", "Stream session stopped")
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        if self._last_peer_message == "no_peers":
                            raise StreamTimeoutError(
                                "No peers responded yet. The torrent may have no seeders online."
                            )
                        raise StreamTimeoutError("Timed out while buffering video data")
                    self._cv.wait(min(remaining, 0.5))

    def iter_range(self, start: int, length: int, chunk_size: int = 64 * 1024) -> Iterator[bytes]:
        """Yield exactly ``length`` bytes from ``start`` as pieces become available."""
        if start < 0 or length <= 0 or start + length > self.file_size:
            raise StreamError("RANGE_NOT_SATISFIABLE", "Requested byte range is outside the file")
        token, _ = self.register_range(start, length)
        pl = self.layout.piece_length
        cursor = start
        end = start + length
        try:
            while cursor < end:
                absolute = self.torrent_offset + cursor
                piece_index = absolute // pl
                local_offset = absolute - piece_index * pl
                piece_data_size = self.layout.piece_size(piece_index)
                available = piece_data_size - local_offset
                if available <= 0:
                    raise StreamError("STREAM_ERROR", "Invalid piece mapping")
                step = min(chunk_size, end - cursor, available)
                data: bytes | None = None
                while data is None:
                    with self._cv:
                        state = self._ranges.get(token)
                        if piece_index not in self._have and state is not None:
                            # The worker may have moved its cursor past this piece after
                            # it was cached and then evicted. Rewind priority to it.
                            try:
                                position = state.pieces.index(piece_index)
                                if position < state.pos:
                                    state.pos = position
                            except ValueError:
                                pass
                            self._cv.notify_all()
                        if piece_index in self._have:
                            path = self._piece_file(piece_index)
                            try:
                                with path.open("rb") as handle:
                                    handle.seek(local_offset)
                                    candidate = handle.read(step)
                                if len(candidate) == step:
                                    data = candidate
                            except OSError:
                                data = None
                            if data is None:
                                # Cache file vanished (evicted/cleaned); force re-download.
                                self._drop_piece_locked(piece_index)
                                self._cv.notify_all()
                        if data is None:
                            # Wait without holding priority updates; re-check on wakeup.
                            if self._error is not None:
                                raise StreamError(*self._error)
                            if self._stop.is_set():
                                raise StreamError("STREAM_STOPPED", "Stream session stopped")
                            self._cv.wait(0.5)
                self._last_access = time.monotonic()
                cursor += len(data)
                yield data
        finally:
            self.release_range(token)

    # ---------------------------------------------------------------- download
    def _drop_piece_locked(self, piece_index: int) -> None:
        if piece_index in self._have:
            self._have.discard(piece_index)
            self._cached_bytes -= self.layout.piece_size(piece_index)
            try:
                self._piece_file(piece_index).unlink(missing_ok=True)
            except OSError:
                pass

    def _active_piece_window(self) -> set[int]:
        window: set[int] = set()
        for state in self._ranges.values():
            for index in state.pieces[state.pos : state.pos + self.PREFETCH_PIECES + 2]:
                window.add(index)
        return window

    def _evict_locked(self, protected: int | None = None) -> None:
        if self._cached_bytes <= self.cache_limit_bytes:
            return
        window = self._active_piece_window()
        candidates = sorted(
            (pi for pi in self._have if pi != protected and pi not in window),
            reverse=False,
        )
        for piece_index in candidates:
            if self._cached_bytes <= int(self.cache_limit_bytes * 0.85):
                break
            self._drop_piece_locked(piece_index)

    def _pick_next_piece_locked(self) -> int | None:
        for state in self._ranges.values():
            pieces = state.pieces
            while state.pos < len(pieces) and pieces[state.pos] in self._have:
                state.pos += 1
            end = min(len(pieces), state.pos + self.PREFETCH_PIECES)
            for index in range(state.pos, end):
                piece_index = pieces[index]
                if piece_index not in self._have:
                    return piece_index
        return None

    def _trigger_discovery(self) -> None:
        with self._lock:
            now = time.monotonic()
            if self._discovery_running or now - self._last_discovery < 5.0:
                return
            self._discovery_running = True
            self._last_discovery = now
        thread = threading.Thread(target=self._discovery_worker, name="tracker-discovery", daemon=True)
        thread.start()

    def _discovery_worker(self) -> None:
        try:
            peers = discover_peers(
                self.layout.trackers,
                bytes.fromhex(self.layout.info_hash),
                STREAM_PEER_ID,
                port=settings.stream_listen_port,
                timeout=4.5,
            )
            with self._lock:
                for peer in peers:
                    if peer not in self._candidates:
                        self._candidates[peer] = None
                while len(self._candidates) > 250:
                    self._candidates.popitem(last=False)
        except Exception:
            logger.debug("peer discovery failed for %s", self.layout.info_hash, exc_info=True)
        finally:
            with self._lock:
                self._discovery_running = False
                self._cv.notify_all()

    def _close_connection(self) -> None:
        if self._connection is not None:
            self._connection.close()
        self._connection = None
        self._connection_peer = None
        self._peers_connected = 0

    def _next_peer(self, tried: set[tuple[str, int]]) -> tuple[str, int] | None:
        now = time.monotonic()
        with self._lock:
            # Prefer reusing the current live connection.
            if self._connection is not None and self._connection_peer is not None:
                peer = self._connection_peer
                if peer not in tried and self._connection.connected:
                    return peer
            for peer in self._candidates.keys():
                if peer in tried:
                    continue
                until = self._failed_until.get(peer, 0.0)
                if until > now:
                    continue
                return peer
        return None

    def _download_piece_with_peers(self, piece_index: int) -> bytes | None:
        piece_len = self.layout.piece_size(piece_index)
        tried: set[tuple[str, int]] = set()
        attempts = 0
        while not self._stop.is_set() and attempts < self.max_peer_attempts:
            peer = self._next_peer(tried)
            if peer is None:
                with self._cv:
                    has_candidates = any(
                        self._failed_until.get(p, 0.0) <= time.monotonic() for p in self._candidates
                    )
                    idle = not self._ranges
                if not has_candidates and not idle:
                    self._trigger_discovery()
                with self._lock:
                    self._last_peer_message = "no_peers"
                return None

            tried.add(peer)
            try:
                if self._connection is not None and self._connection_peer == peer:
                    connection = self._connection
                else:
                    self._close_connection()
                    connection = PeerConnection(
                        peer[0],
                        peer[1],
                        bytes.fromhex(self.layout.info_hash),
                        connect_timeout=self.peer_connect_timeout,
                    )
                    self._connection = connection
                    self._connection_peer = peer
                    self._peers_connected = 1
                    self._last_peer_message = "connected"
                if not connection.has_piece(piece_index):
                    # Peer does not advertise this piece; keep it for later pieces.
                    self._close_connection()
                    continue
                with self._cv:
                    self._last_peer_message = "downloading"
                data = connection.download_piece(piece_index, piece_len, timeout=self.piece_timeout)
                if len(data) != piece_len:
                    raise PeerProtocolError("short piece")
                return data
            except Exception as exc:
                logger.debug(
                    "peer %s:%s failed on piece %s: %s", peer[0], peer[1], piece_index, exc
                )
                self._close_connection()
                with self._lock:
                    self._failed_until[peer] = time.monotonic() + 15.0
                attempts += 1
        return None

    def _store_piece(self, piece_index: int, data: bytes, started_at: float) -> bool:
        expected_hash = self._expected_hash(piece_index)
        if hashlib.sha1(data).digest() != expected_hash:
            logger.warning("hash mismatch for piece %s of %s", piece_index, self.layout.info_hash[:10])
            return False
        target = self._piece_file(piece_index)
        temp = self.pieces_dir / f".{piece_index}.{secrets.token_hex(4)}.tmp"
        try:
            temp.write_bytes(data)
            os.replace(temp, target)
        except OSError:
            try:
                temp.unlink(missing_ok=True)
            except OSError:
                pass
            logger.exception("failed to write piece cache for %s", self.layout.info_hash[:10])
            return False
        now = time.monotonic()
        with self._lock:
            if piece_index not in self._have:
                self._have.add(piece_index)
                self._cached_bytes += len(data)
            self._downloaded_pieces += 1
            self._downloaded_bytes_total += len(data)
            self._last_data_at = now
            self._rate_window.append((now, len(data)))
            while self._rate_window and now - self._rate_window[0][0] > 5.0:
                self._rate_window.popleft()
            self._evict_locked(protected=piece_index)
            self._cv.notify_all()
        return True

    def _download_rate_locked(self) -> int:
        now = time.monotonic()
        while self._rate_window and now - self._rate_window[0][0] > 5.0:
            self._rate_window.popleft()
        if not self._rate_window:
            return 0
        total = sum(item[1] for item in self._rate_window)
        span = max(1.0, now - self._rate_window[0][0])
        return int(total / span)

    def _run(self) -> None:
        try:
            while not self._stop.is_set():
                with self._cv:
                    piece_index = self._pick_next_piece_locked()
                    while piece_index is None and not self._stop.is_set():
                        idle_for = time.monotonic() - self._last_access
                        if not self._ranges and idle_for > self.idle_timeout:
                            self._stop.set()
                            break
                        self._cv.wait(0.5)
                        piece_index = self._pick_next_piece_locked()
                if self._stop.is_set() or piece_index is None:
                    continue

                started = time.monotonic()
                data = self._download_piece_with_peers(piece_index)
                if data is None or self._stop.is_set():
                    if not self._stop.is_set():
                        with self._cv:
                            self._last_peer_message = "no_peers"
                            self._cv.wait(1.0)
                    continue

                if not self._store_piece(piece_index, data, started):
                    # Bad data: ban the current peer briefly and retry with another.
                    with self._lock:
                        if self._connection_peer is not None:
                            self._failed_until[self._connection_peer] = time.monotonic() + 30.0
                    self._close_connection()
                    continue

                # Give other threads a chance to consume data / release ranges.
                with self._cv:
                    self._cv.notify_all()
        except Exception as exc:  # pragma: no cover - defensive
            logger.exception("native stream worker crashed for %s", self.layout.info_hash)
            with self._cv:
                self._error = ("STREAM_ERROR", str(exc))
                self._cv.notify_all()
        finally:
            self._close_connection()
            with self._cv:
                self._cv.notify_all()

    # ------------------------------------------------------------------ status
    def status(self) -> dict:
        with self._lock:
            needed = len(self.needed_pieces)
            completed_pieces = sum(1 for pi in self._have if self.first_piece <= pi <= self.last_piece)
            completed_bytes = 0
            file_start = self.torrent_offset
            file_end = file_start + self.file_size
            pl = self.layout.piece_length
            for pi in self._have:
                piece_start = pi * pl
                piece_end = min(piece_start + pl, self.layout.total_length)
                overlap = min(piece_end, file_end) - max(piece_start, file_start)
                if overlap > 0:
                    completed_bytes += overlap
            completed_bytes = min(self.file_size, completed_bytes)

            pending = False
            for state in self._ranges.values():
                for index in range(state.pos, len(state.pieces)):
                    if state.pieces[index] not in self._have:
                        pending = True
                        break
                if pending:
                    break

            if self._error is not None:
                state = "error"
            elif self._stop.is_set():
                state = "stopped"
            elif pending and self._last_peer_message == "downloading" and self._peers_connected > 0:
                state = "downloading"
            elif pending and self._last_peer_message == "no_peers":
                state = "buffering"
            elif pending:
                state = "buffering"
            else:
                state = "ready"
            message = self._error[1] if self._error else (
                "waiting_peers" if self._last_peer_message == "no_peers" and pending else None
            )
            return {
                "engine": "native",
                "state": state,
                "progress": round(completed_bytes / self.file_size, 4) if self.file_size else 0.0,
                "downloaded_bytes": completed_bytes,
                "total_bytes": self.file_size,
                "download_rate": self._download_rate_locked(),
                "peers": self._peers_connected,
                "discovered_peers": len(self._candidates),
                "message": message,
                "active": not self._stop.is_set(),
                "file_name": self.file_path,
                "file_index": self.file_index,
                "info_hash": self.layout.info_hash,
                "pieces_total": needed,
                "pieces_cached": completed_pieces,
            }

    def stop(self) -> None:
        self._stop.set()
        self._close_connection()
        with self._cv:
            self._cv.notify_all()

    def join(self, timeout: float = 3.0) -> None:
        if self._thread is not None:
            self._thread.join(timeout=timeout)

    @property
    def active_streams(self) -> int:
        with self._lock:
            return len(self._ranges)

    @property
    def last_access(self) -> float:
        return self._last_access

    @property
    def stopped(self) -> bool:
        return self._stop.is_set()
