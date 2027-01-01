"""BEP 9 (ut_metadata) metadata downloader over the BitTorrent peer protocol."""
from __future__ import annotations

import ipaddress
import logging
import math
import secrets
import socket
import struct
import time
from typing import Any

from app.crawler.bencode import BencodeError, decode_prefix, encode

logger = logging.getLogger("cansays.crawler.metadata")

PSTR = b"BitTorrent protocol"
EXTENDED_ID = 20
OUR_UT_METADATA_ID = 1
METADATA_PIECE_SIZE = 16384
MAX_MESSAGE_LENGTH = 2 * 1024 * 1024


class MetadataDownloadError(RuntimeError):
    pass


def make_peer_id() -> bytes:
    # Azureus-style peer id: -CS1000- + 12 random bytes
    return b"-CS1000-" + secrets.token_bytes(12)


CLIENT_PEER_ID = make_peer_id()


def _is_public_peer(ip: str) -> bool:
    try:
        addr = ipaddress.ip_address(ip)
    except ValueError:
        return False
    return addr.is_global


def _recv_exact(sock: socket.socket, size: int, deadline: float) -> bytes:
    chunks = bytearray()
    while len(chunks) < size:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError("metadata download timed out")
        sock.settimeout(min(remaining, 2.0))
        try:
            chunk = sock.recv(size - len(chunks))
        except socket.timeout:
            continue
        if not chunk:
            raise ConnectionError("peer closed connection")
        chunks.extend(chunk)
    return bytes(chunks)


def _send_message(sock: socket.socket, message_id: int, payload: bytes = b"") -> None:
    body = bytes([message_id]) + payload
    sock.sendall(struct.pack(">I", len(body)) + body)


def _send_extended(sock: socket.socket, ext_id: int, payload: bytes) -> None:
    _send_message(sock, EXTENDED_ID, bytes([ext_id]) + payload)


def _read_message(sock: socket.socket, deadline: float) -> tuple[int | None, bytes]:
    header = _recv_exact(sock, 4, deadline)
    (length,) = struct.unpack(">I", header)
    if length == 0:
        return None, b""  # keep-alive
    if length > MAX_MESSAGE_LENGTH:
        raise MetadataDownloadError("peer message too large")
    body = _recv_exact(sock, length, deadline)
    return body[0], body[1:]


def download_metadata(
    peer_ip: str,
    peer_port: int,
    info_hash: bytes,
    *,
    timeout: float = 12.0,
    max_size: int = 8 * 1024 * 1024,
    allow_private: bool = False,
    peer_id: bytes = CLIENT_PEER_ID,
) -> bytes | None:
    """Fetch the raw bencoded info dictionary for ``info_hash`` from a peer.

    Returns ``None`` on any protocol/network failure; never raises for expected
    network errors so DHT crawler workers can simply move on to the next peer.
    """
    if len(info_hash) != 20:
        return None
    if not allow_private and not _is_public_peer(peer_ip):
        return None
    if not (0 < peer_port < 65536):
        return None

    deadline = time.monotonic() + max(1.0, float(timeout))
    sock: socket.socket | None = None
    try:
        sock = socket.create_connection(
            (peer_ip, int(peer_port)), timeout=min(5.0, max(1.0, float(timeout) / 3))
        )
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)

        reserved = bytearray(8)
        reserved[5] |= 0x10  # BEP 10 extension protocol
        handshake = bytes([len(PSTR)]) + PSTR + bytes(reserved) + info_hash + peer_id
        sock.sendall(handshake)

        remote = _recv_exact(sock, 68, deadline)
        if remote[0] != 19 or remote[1:20] != PSTR:
            return None
        if remote[28:48] != info_hash:
            return None
        if not (remote[25] & 0x10):
            return None

        # Advertise our extension protocol. We only need ut_metadata.
        ext_handshake = encode(
            {
                b"m": {b"ut_metadata": OUR_UT_METADATA_ID},
                b"v": b"Cansays Metadata Crawler 1.0",
                b"metadata_size": 0,
                b"p": 0,
                b"reqq": 64,
            }
        )
        _send_extended(sock, 0, ext_handshake)

        peer_ut_metadata: int | None = None
        metadata_size: int | None = None
        pieces: dict[int, bytes] = {}
        num_pieces = 0
        requested_at: dict[int, float] = {}
        rejects: dict[int, int] = {}

        while time.monotonic() < deadline:
            message_id, payload = _read_message(sock, deadline)

            # Keep the connection alive while waiting for data messages.
            if message_id is None:
                continue
            if message_id != EXTENDED_ID or not payload:
                continue
            ext_id = payload[0]
            body = payload[1:]

            if ext_id == 0:
                # Extended handshake from the peer.
                try:
                    data, _ = decode_prefix(body, 0)
                except BencodeError:
                    continue
                if not isinstance(data, dict):
                    continue
                mapping = data.get(b"m") or {}
                if isinstance(mapping, dict) and isinstance(mapping.get(b"ut_metadata"), int):
                    peer_ut_metadata = mapping[b"ut_metadata"]
                if isinstance(data.get(b"metadata_size"), int):
                    metadata_size = data[b"metadata_size"]
                if metadata_size is None or metadata_size <= 0 or metadata_size > max_size:
                    return None
                if peer_ut_metadata is None or peer_ut_metadata <= 0:
                    return None
                num_pieces = math.ceil(metadata_size / METADATA_PIECE_SIZE)
                if num_pieces <= 0 or num_pieces > 1024:
                    return None
                # Request every metadata piece up-front (pipelined).
                for index in range(num_pieces):
                    _send_extended(
                        sock,
                        peer_ut_metadata,
                        encode({b"msg_type": 0, b"piece": index}),
                    )
                    requested_at[index] = time.monotonic()
                continue

            if ext_id != OUR_UT_METADATA_ID:
                continue

            # ut_metadata message from the peer: bencoded header followed by data.
            try:
                header, offset = decode_prefix(body, 0)
            except BencodeError:
                continue
            if not isinstance(header, dict):
                continue
            msg_type = header.get(b"msg_type")
            piece_index = header.get(b"piece")
            if not isinstance(piece_index, int) or piece_index < 0 or piece_index >= max(1, num_pieces):
                continue

            if msg_type == 1:  # data
                data_chunk = body[offset:]
                if not data_chunk:
                    continue
                pieces[piece_index] = data_chunk
                requested_at.pop(piece_index, None)
                if num_pieces and len(pieces) >= num_pieces:
                    assembled = b"".join(pieces[i] for i in range(num_pieces))
                    if metadata_size is not None:
                        assembled = assembled[:metadata_size]
                    return assembled
            elif msg_type == 2:  # reject
                if metadata_size is None or peer_ut_metadata is None:
                    continue
                count = rejects.get(piece_index, 0) + 1
                rejects[piece_index] = count
                if count <= 2:
                    _send_extended(
                        sock,
                        peer_ut_metadata,
                        encode({b"msg_type": 0, b"piece": piece_index}),
                    )
                    requested_at[piece_index] = time.monotonic()
            # msg_type 0 (request) is not expected from a peer; ignore.

        return None
    except (OSError, TimeoutError, ConnectionError, MetadataDownloadError, BencodeError) as exc:
        logger.debug("metadata fetch %s:%s failed: %s", peer_ip, peer_port, exc)
        return None
    except Exception as exc:  # defensive: malformed peer data must never kill a worker
        logger.debug("metadata fetch %s:%s unexpected error: %s", peer_ip, peer_port, exc)
        return None
    finally:
        if sock is not None:
            try:
                sock.close()
            except OSError:
                pass
