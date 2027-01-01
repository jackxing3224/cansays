"""Helpers to build deterministic test torrent metadata and peer servers."""
from __future__ import annotations

import hashlib
import math
import socket
import struct
import threading
from typing import Iterable

from app.crawler.bencode import decode_prefix, encode

PSTR = b"BitTorrent protocol"
BLOCK = 16384


def build_torrent_metadata(
    name: str,
    files: list[tuple[str, bytes]] | list[tuple[str, int]],
    *,
    piece_length: int = 16384,
    comment: str = "test torrent",
    announce: str | None = "udp://tracker.example.com:1337/announce",
) -> tuple[bytes, bytes, bytes]:
    """Return (torrent_file_bytes, raw_info_bytes, content_bytes) for test torrents.

    When files carry real bytes they are concatenated into the piece payload so
    the same fixture can seed and stream actual content.
    """
    content = b""
    if files and isinstance(files[0][1], (bytes, bytearray)):
        content = b"".join(bytes(data) for _, data in files)
        file_entries = []
        for path, data in files:
            segments = [seg.encode("utf-8") for seg in path.split("/")]
            file_entries.append({b"length": len(data), b"path": segments})
        total_size = len(content)
    else:
        total_size = sum(int(size) for _, size in files)
        file_entries = []
        for path, size in files:
            segments = [seg.encode("utf-8") for seg in path.split("/")]
            file_entries.append({b"length": int(size), b"path": segments})

    piece_count = max(1, math.ceil(total_size / piece_length))
    if content:
        pieces = b""
        for index in range(piece_count):
            chunk = content[index * piece_length : (index + 1) * piece_length]
            pieces += hashlib.sha1(chunk).digest()
    else:
        # Size-only fixtures use deterministic synthetic hashes (no huge buffers).
        pieces = b"".join(hashlib.sha1(f"piece-{index}".encode()).digest() for index in range(piece_count))

    if len(file_entries) == 1 and "/" not in files[0][0]:
        info = {
            b"name": files[0][0].encode("utf-8"),
            b"length": int(total_size),
            b"piece length": piece_length,
            b"pieces": pieces,
        }
    else:
        info = {
            b"name": name.encode("utf-8"),
            b"files": file_entries,
            b"piece length": piece_length,
            b"pieces": pieces,
        }
    raw_info = encode(info)
    torrent = {b"info": info, b"created by": b"pytest", b"comment": comment.encode("utf-8")}
    if announce:
        torrent[b"announce"] = announce.encode("utf-8")
    return encode(torrent), raw_info, content


class FakeSeeder(threading.Thread):
    """Tiny BitTorrent seed server for a single-file torrent's piece table."""

    def __init__(self, content: bytes, piece_length: int, *, piece_size_override: int | None = None):
        super().__init__(daemon=True)
        self.content = content
        self.piece_length = piece_length
        self.piece_count = max(1, math.ceil(len(content) / piece_length))
        self.bitfield = bytearray((self.piece_count + 7) // 8)
        for index in range(self.piece_count):
            self.bitfield[index // 8] |= 0x80 >> (index % 8)
        self.server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.server.bind(("127.0.0.1", 0))
        self.server.listen(8)
        self.server.settimeout(0.3)
        self.port = self.server.getsockname()[1]
        self._stop = threading.Event()
        self.connections = 0
        self.requests_served = 0

    def run(self) -> None:
        while not self._stop.is_set():
            try:
                conn, _ = self.server.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            self.connections += 1
            threading.Thread(target=self._serve, args=(conn,), daemon=True).start()

    def _serve(self, conn: socket.socket) -> None:
        try:
            conn.settimeout(15)
            handshake = self._recv_exact(conn, 68)
            if not handshake or handshake[0] != 19:
                return
            info_hash = handshake[28:48]
            reserved = bytearray(8)
            reserved[5] |= 0x10
            conn.sendall(bytes([19]) + PSTR + bytes(reserved) + info_hash + b"-SEED01-" + b"0" * 12)
            # bitfield, unchoke
            conn.sendall(struct.pack(">IB", 1 + len(self.bitfield), 5) + bytes(self.bitfield))
            conn.sendall(struct.pack(">IB", 1, 1))
            buffer = b""
            while not self._stop.is_set():
                try:
                    data = conn.recv(65536)
                except socket.timeout:
                    continue
                if not data:
                    break
                buffer += data
                while len(buffer) >= 4:
                    (length,) = struct.unpack(">I", buffer[:4])
                    if length == 0:
                        buffer = buffer[4:]
                        continue
                    if len(buffer) < 4 + length:
                        break
                    body = buffer[4 : 4 + length]
                    buffer = buffer[4 + length :]
                    message_id = body[0]
                    if message_id == 6 and len(body) >= 13:
                        index, begin, block_len = struct.unpack(">III", body[1:13])
                        piece = self.content[index * self.piece_length : (index + 1) * self.piece_length]
                        block = piece[begin : begin + block_len]
                        conn.sendall(struct.pack(">IBII", 9 + len(block), 7, index, begin) + block)
                        self.requests_served += 1
        except OSError:
            pass
        finally:
            try:
                conn.close()
            except OSError:
                pass

    @staticmethod
    def _recv_exact(conn: socket.socket, size: int) -> bytes:
        data = b""
        while len(data) < size:
            chunk = conn.recv(size - len(data))
            if not chunk:
                return b""
            data += chunk
        return data

    def stop(self) -> None:
        self._stop.set()
        try:
            self.server.close()
        except OSError:
            pass


class FakeMetadataPeer(threading.Thread):
    """Serves BEP 9 ut_metadata for a raw info dictionary."""

    def __init__(self, info_hash: bytes, metadata: bytes, *, piece_size: int = 16384):
        super().__init__(daemon=True)
        self.info_hash = info_hash
        self.metadata = metadata
        self.piece_size = piece_size
        self.server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        self.server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.server.bind(("127.0.0.1", 0))
        self.server.listen(4)
        self.server.settimeout(0.3)
        self.port = self.server.getsockname()[1]
        self._stop = threading.Event()
        self.sent_pieces = 0

    def run(self) -> None:
        while not self._stop.is_set():
            try:
                conn, _ = self.server.accept()
            except socket.timeout:
                continue
            except OSError:
                break
            threading.Thread(target=self._serve, args=(conn,), daemon=True).start()

    @staticmethod
    def _recv_exact(conn, size):
        data = b""
        while len(data) < size:
            chunk = conn.recv(size - len(data))
            if not chunk:
                return b""
            data += chunk
        return data

    @staticmethod
    def _extended(conn, ext_id: int, payload: bytes) -> None:
        body = bytes([20, ext_id]) + payload
        conn.sendall(struct.pack(">I", len(body)) + body)

    def _serve(self, conn: socket.socket) -> None:
        try:
            conn.settimeout(10)
            handshake = self._recv_exact(conn, 68)
            if not handshake or handshake[0] != 19:
                return
            info_hash = handshake[28:48]
            reserved = bytearray(8)
            reserved[5] |= 0x10
            conn.sendall(bytes([19]) + PSTR + bytes(reserved) + self.info_hash + b"-META01-" + b"1" * 12)
            # Our ut_metadata id = 2; advertise metadata_size.
            self._extended(conn, 0, encode({b"m": {b"ut_metadata": 2}, b"metadata_size": len(self.metadata)}))
            client_ut_metadata = 1
            buffer = b""
            while not self._stop.is_set():
                try:
                    data = conn.recv(65536)
                except socket.timeout:
                    continue
                if not data:
                    break
                buffer += data
                while len(buffer) >= 4:
                    (length,) = struct.unpack(">I", buffer[:4])
                    if length == 0:
                        buffer = buffer[4:]
                        continue
                    if len(buffer) < 4 + length:
                        break
                    body = buffer[4 : 4 + length]
                    buffer = buffer[4 + length :]
                    if body[0] != 20 or len(body) < 2:
                        continue
                    ext_id = body[1]
                    if ext_id == 0:
                        try:
                            data_dict, _ = decode_prefix(body[2:], 0)
                            mapping = data_dict.get(b"m", {})
                            if isinstance(mapping, dict) and isinstance(mapping.get(b"ut_metadata"), int):
                                client_ut_metadata = mapping[b"ut_metadata"]
                        except Exception:
                            pass
                        continue
                    if ext_id == 2:
                        header, _ = decode_prefix(body[2:], 0)
                        if header.get(b"msg_type") == 0:
                            piece = int(header[b"piece"])
                            chunk = self.metadata[piece * self.piece_size : (piece + 1) * self.piece_size]
                            payload = encode(
                                {b"msg_type": 1, b"piece": piece, b"total_size": len(self.metadata)}
                            ) + chunk
                            self._extended(conn, client_ut_metadata, payload)
                            self.sent_pieces += 1
        except Exception:
            pass
        finally:
            try:
                conn.close()
            except OSError:
                pass

    def stop(self) -> None:
        self._stop.set()
        try:
            self.server.close()
        except OSError:
            pass
