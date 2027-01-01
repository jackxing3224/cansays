"""A tiny single-file BitTorrent seeder used by the local demo reel."""
from __future__ import annotations

import logging
import socket
import struct
import threading
import time
from pathlib import Path

logger = logging.getLogger("cansays.local_seeder")
PSTR = b"BitTorrent protocol"


class SimpleSeeder(threading.Thread):
    """Serves one single-file torrent over the classic peer wire protocol."""

    def __init__(
        self,
        file_path: Path,
        piece_length: int,
        info_hash_hex: str,
        *,
        host: str = "127.0.0.1",
        port: int = 6899,
        peer_id: bytes | None = None,
    ) -> None:
        super().__init__(daemon=True, name="cansays-local-seeder")
        self.file_path = Path(file_path)
        self.piece_length = int(piece_length)
        self.file_size = self.file_path.stat().st_size
        self.piece_count = max(1, (self.file_size + self.piece_length - 1) // self.piece_length)
        self.info_hash = bytes.fromhex(info_hash_hex)
        self.host = host
        self.port = int(port)
        self.peer_id = peer_id or (b"-CSDEMO-" + b"L" * 12)
        self._stop = threading.Event()
        self._server: socket.socket | None = None
        self.requests_served = 0
        self.connections = 0
        self._lock = threading.Lock()

        self.bitfield = bytearray((self.piece_count + 7) // 8)
        for index in range(self.piece_count):
            self.bitfield[index // 8] |= 0x80 >> (index % 8)

    def _read_block(self, index: int, begin: int, length: int) -> bytes:
        piece_start = index * self.piece_length
        piece_end = min(self.file_size, piece_start + self.piece_length)
        start = piece_start + begin
        end = min(piece_end, start + length)
        if start >= self.file_size or start >= end:
            return b""
        with self.file_path.open("rb") as handle:
            handle.seek(start)
            return handle.read(end - start)

    def _serve(self, conn: socket.socket) -> None:
        try:
            conn.settimeout(30)
            handshake = self._recv_exact(conn, 68)
            if not handshake or handshake[0] != 19:
                return
            if handshake[28:48] != self.info_hash:
                return
            reserved = bytearray(8)
            reserved[5] |= 0x10
            conn.sendall(bytes([19]) + PSTR + bytes(reserved) + self.info_hash + self.peer_id)
            conn.sendall(struct.pack(">IB", 1 + len(self.bitfield), 5) + bytes(self.bitfield))
            conn.sendall(struct.pack(">IB", 1, 1))  # unchoke
            buffer = b""
            while not self._stop.is_set():
                try:
                    data = conn.recv(65536)
                except socket.timeout:
                    conn.sendall(struct.pack(">I", 0))  # keep-alive
                    continue
                if not data:
                    break
                buffer += data
                while len(buffer) >= 4:
                    (length,) = struct.unpack(">I", buffer[:4])
                    if length == 0:
                        buffer = buffer[4:]
                        continue
                    if length > 1024:
                        return
                    if len(buffer) < 4 + length:
                        break
                    body = buffer[4 : 4 + length]
                    buffer = buffer[4 + length :]
                    message_id = body[0]
                    if message_id == 6 and len(body) >= 13:
                        index, begin, block_len = struct.unpack(">III", body[1:13])
                        block = self._read_block(index, begin, block_len)
                        if block:
                            conn.sendall(struct.pack(">IBII", 9 + len(block), 7, index, begin) + block)
                            with self._lock:
                                self.requests_served += 1
                    elif message_id == 2:  # interested
                        conn.sendall(struct.pack(">IB", 1, 1))
        except OSError:
            pass
        finally:
            try:
                conn.close()
            except OSError:
                pass

    @staticmethod
    def _recv_exact(conn: socket.socket, size: int) -> bytes:
        chunks = bytearray()
        while len(chunks) < size:
            chunk = conn.recv(size - len(chunks))
            if not chunk:
                return b""
            chunks.extend(chunk)
        return bytes(chunks)

    def run(self) -> None:
        server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        server.bind((self.host, self.port))
        server.listen(16)
        server.settimeout(0.4)
        self._server = server
        self.port = server.getsockname()[1]
        logger.info("Local seeder listening on %s:%s for %s", self.host, self.port, self.file_path.name)
        try:
            while not self._stop.is_set():
                try:
                    conn, _addr = server.accept()
                except socket.timeout:
                    continue
                except OSError:
                    break
                with self._lock:
                    self.connections += 1
                threading.Thread(target=self._serve, args=(conn,), daemon=True).start()
        finally:
            try:
                server.close()
            except OSError:
                pass

    def stop(self) -> None:
        self._stop.set()
        if self._server is not None:
            try:
                self._server.close()
            except OSError:
                pass
