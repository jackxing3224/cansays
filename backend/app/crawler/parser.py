"""Parse BitTorrent metadata (info dictionary / full torrent) into catalog fields."""
from __future__ import annotations

import hashlib
import logging
from dataclasses import dataclass, field
from typing import Any

from app.core.timeutil import timestamp_or_none
from app.crawler.bencode import BencodeError, decode, encode
from app.services.torrent_utils import analyze_files, merge_trackers

logger = logging.getLogger("cansays.crawler.parser")

MAX_FILES = 20_000
MAX_NAME_LENGTH = 400


class MetadataParseError(ValueError):
    pass


@dataclass
class ParsedTorrent:
    info_hash: str
    raw_info: bytes
    name: str
    category: str
    extension: str
    size_bytes: int
    file_count: int
    is_video: bool
    primary_file_index: int | None
    files: list[dict[str, Any]] = field(default_factory=list)
    trackers: list[str] = field(default_factory=list)
    comment: str | None = None
    created_by: str | None = None
    publisher: str | None = None
    publisher_url: str | None = None
    published_at: object | None = None
    data_hash: str = ""
    piece_length: int = 0
    piece_hashes: bytes = b""


def _decode_text(value: Any, fallbacks: list[str] | None = None, *, max_length: int = 512) -> str:
    if isinstance(value, str):
        text = value
    elif isinstance(value, (bytes, bytearray)):
        raw = bytes(value)
        encodings = list(fallbacks or []) + ["utf-8", "gb18030", "big5", "latin-1"]
        text = ""
        for encoding in encodings:
            try:
                text = raw.decode(encoding)
                break
            except (UnicodeDecodeError, LookupError):
                continue
        if not text:
            text = raw.decode("utf-8", "ignore")
    else:
        return ""
    text = "".join(ch for ch in text if ch == "\n" or ch == "\t" or ord(ch) >= 32)
    return text.strip()[:max_length]


def _pick_text(mapping: dict[bytes, Any], key: bytes, encoding: str) -> str:
    utf8_key = key + b".utf-8"
    if utf8_key in mapping:
        return _decode_text(mapping[utf8_key], ["utf-8"])
    if key in mapping:
        return _decode_text(mapping[key], [encoding, "utf-8", "gb18030", "big5"])
    return ""


def _extract_trackers(mapping: dict[bytes, Any], encoding: str) -> list[str]:
    found: list[str] = []
    for key in (b"announce", b"announce-list"):
        value = mapping.get(key)
        if isinstance(value, bytes):
            found.append(_decode_text(value, [encoding, "utf-8"]))
        elif isinstance(value, list):
            for tier in value:
                if isinstance(tier, list):
                    for item in tier:
                        if isinstance(item, bytes):
                            found.append(_decode_text(item, [encoding, "utf-8"]))
                elif isinstance(tier, bytes):
                    found.append(_decode_text(tier, [encoding, "utf-8"]))
    return merge_trackers(found, include_defaults=True)


def parse_torrent_metadata(
    raw: bytes,
    *,
    expected_info_hash: str | None = None,
    all_trackers: bool = True,
) -> ParsedTorrent:
    """Parse bencoded info dict (or full .torrent file) and classify its contents.

    If `raw` is a full torrent dictionary containing an ``info`` key, the raw
    info bytes are extracted and canonicalised. For BEP 9 metadata blobs (the
    bencoded info dictionary itself) the original bytes are preserved so that
    SHA-1 verification stays valid.
    """
    if not raw:
        raise MetadataParseError("Empty metadata")
    try:
        top = decode(raw)
    except BencodeError as exc:
        raise MetadataParseError(f"Invalid bencode: {exc}") from exc
    if not isinstance(top, dict):
        raise MetadataParseError("Metadata root must be a dictionary")

    outer: dict[bytes, Any] = top
    info: dict[bytes, Any] = top
    if b"info" in top and isinstance(top[b"info"], dict):
        info = top[b"info"]
        raw_info = encode(info)
    else:
        raw_info = raw

    if not info:
        raise MetadataParseError("Missing info dictionary")
    if not isinstance(info.get(b"name") or info.get(b"name.utf-8"), (bytes, str)):
        raise MetadataParseError("Missing torrent name")

    pieces = info.get(b"pieces")
    if not isinstance(pieces, bytes) or not pieces:
        raise MetadataParseError("Missing piece hashes")
    if len(pieces) % 20 != 0:
        raise MetadataParseError("Invalid piece hashes length")

    try:
        piece_length = int(info.get(b"piece length") or 0)
    except (TypeError, ValueError) as exc:
        raise MetadataParseError("Invalid piece length") from exc
    if piece_length <= 0 or piece_length > 128 * 1024 * 1024:
        raise MetadataParseError("Unsupported piece length")
    if piece_length & (piece_length - 1):
        # Not strictly required by the spec, but all sane torrents use powers of two.
        if piece_length < 16384:
            raise MetadataParseError("Piece length too small")

    encoding = _decode_text(outer.get(b"encoding"), ["ascii"], max_length=32) or "utf-8"
    name = _pick_text(info, b"name", encoding) or "Unnamed torrent"
    name = name.replace("/", " ").replace("\\", " ").strip()[:MAX_NAME_LENGTH] or "Unnamed torrent"

    raw_files: list[dict[str, Any]] = []
    if isinstance(info.get(b"files"), list):
        file_entries = info[b"files"]
        if len(file_entries) > MAX_FILES:
            raise MetadataParseError("Too many files in torrent")
        for position, entry in enumerate(file_entries):
            if not isinstance(entry, dict):
                continue
            length = entry.get(b"length")
            if not isinstance(length, int) or length < 0:
                continue
            path = ""
            path_value = entry.get(b"path.utf-8") or entry.get(b"path")
            if isinstance(path_value, list):
                segments = [
                    _decode_text(segment, [encoding, "utf-8", "gb18030", "big5"], max_length=255)
                    for segment in path_value
                ]
                path = "/".join(seg for seg in segments if seg)
            elif isinstance(path_value, bytes):
                path = _decode_text(path_value, [encoding, "utf-8"])
            if not path:
                path = f"{name}/file_{position + 1}"
            raw_files.append({"file_index": position, "path": path, "length": length})
    else:
        length = info.get(b"length")
        if not isinstance(length, int) or length < 0:
            raise MetadataParseError("Missing file length")
        raw_files.append({"file_index": 0, "path": name, "length": length})

    if not raw_files:
        raise MetadataParseError("Torrent contains no files")

    analysis = analyze_files(raw_files)
    if analysis["files"]:
        # validate piece count against total size
        expected_pieces = (analysis["size_bytes"] + piece_length - 1) // piece_length
        actual_pieces = len(pieces) // 20
        if analysis["size_bytes"] > 0 and actual_pieces < expected_pieces:
            raise MetadataParseError("Piece hashes do not cover torrent size")

    info_hash = hashlib.sha1(raw_info).hexdigest()
    if expected_info_hash and info_hash != expected_info_hash.lower():
        raise MetadataParseError("Info hash mismatch")

    comment = _pick_text(outer, b"comment", encoding)[:400] or None
    created_by = _pick_text(outer, b"created by", encoding)[:64] or None
    publisher = _pick_text(outer, b"publisher", encoding)[:200] or None
    publisher_url = _pick_text(outer, b"publisher-url", encoding)[:400] or None
    published_at = timestamp_or_none(outer.get(b"creation date"))
    trackers = _extract_trackers(outer, encoding) if all_trackers else []

    return ParsedTorrent(
        info_hash=info_hash,
        raw_info=raw_info,
        name=name,
        category=analysis["category"],
        extension=analysis["extension"],
        size_bytes=int(analysis["size_bytes"]),
        file_count=int(analysis["file_count"]),
        is_video=bool(analysis["is_video"]),
        primary_file_index=analysis["primary_file_index"],
        files=analysis["files"],
        trackers=trackers,
        comment=comment,
        created_by=created_by,
        publisher=publisher,
        publisher_url=publisher_url,
        published_at=published_at,
        data_hash=hashlib.md5(pieces).hexdigest(),
        piece_length=piece_length,
        piece_hashes=pieces,
    )
