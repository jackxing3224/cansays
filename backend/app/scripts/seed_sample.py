"""Register the bundled demo reel as a real streamable torrent.

    python -m app.scripts.seed_sample

Creates ``demo_assets/sample_reel.torrent`` and ``demo_assets/sample_meta.json``
for the local seeder (``python -m app.scripts.local_seeder``).
"""
from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path

from app.core.config import BACKEND_DIR, settings
from app.core.database import SessionLocal, init_db
from app.core.timeutil import utcnow
from app.crawler.bencode import encode
from app.crawler.parser import parse_torrent_metadata
from app.services.ingest import store_parsed_torrent
from app.services.torrent_utils import build_torrent_blob

ASSET_DIR = BACKEND_DIR / "demo_assets"
VIDEO_FILE = ASSET_DIR / "sample_reel.mp4"
TORRENT_NAME = "Cansays Sample Reel (2026) 720p.mp4"
PIECE_LENGTH = 32768
LOCAL_SEEDER_PORT = 6899


def seed_sample() -> dict:
    if not VIDEO_FILE.is_file():
        raise FileNotFoundError(
            f"{VIDEO_FILE} is missing. Run scripts/generate_sample_reel.py to create it."
        )
    data = VIDEO_FILE.read_bytes()
    total = len(data)
    pieces = b""
    for offset in range(0, total, PIECE_LENGTH):
        pieces += hashlib.sha1(data[offset : offset + PIECE_LENGTH]).digest()
    info = {
        b"name": TORRENT_NAME.encode("utf-8"),
        b"length": total,
        b"piece length": PIECE_LENGTH,
        b"pieces": pieces,
    }
    trackers = settings.default_tracker_list
    outer = {
        b"info": info,
        b"announce": trackers[0].encode(),
        b"announce-list": [[t.encode()] for t in trackers],
        b"comment": (
            "Cansays bundled demo reel - a short motion-graphic clip streamed from the local "
            "seeder to demonstrate torrent video playback (HTTP Range streaming)."
        ).encode("utf-8"),
        b"created by": b"Cansays Local Sample",
        b"creation date": 1798713600,  # 2026-12-31 00:00:00 UTC, stable for reproducible hashes
    }
    torrent_bytes = encode(outer)
    parsed = parse_torrent_metadata(torrent_bytes)
    init_db()
    db = SessionLocal()
    try:
        torrent, _created = store_parsed_torrent(db, parsed, source="sample", replace=True)
        torrent.source = "sample"
        torrent.seeders = 1
        torrent.leechers = 0
        torrent.download_count = 142
        torrent.view_count = 386
        torrent.discovered_at = utcnow()
        torrent.last_seen_at = utcnow()
        db.commit()
        info_hash = torrent.info_hash
        file_index = torrent.primary_file_index
    finally:
        db.close()

    ASSET_DIR.mkdir(parents=True, exist_ok=True)
    (ASSET_DIR / "sample_reel.torrent").write_bytes(
        build_torrent_blob(parsed.raw_info, trackers, comment=parsed.comment, created_by="Cansays Local Sample")
    )
    meta = {
        "info_hash": info_hash,
        "name": TORRENT_NAME,
        "file_name": "sample_reel.mp4",
        "file_size": total,
        "piece_length": PIECE_LENGTH,
        "piece_count": math.ceil(total / PIECE_LENGTH),
        "file_index": file_index,
        "seeder_host": "127.0.0.1",
        "seeder_port": LOCAL_SEEDER_PORT,
    }
    (ASSET_DIR / "sample_meta.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    return meta


if __name__ == "__main__":
    result = seed_sample()
    print("Sample reel torrent ready:")
    for key, value in result.items():
        print(f"  {key}: {value}")
    print(f"  file: {VIDEO_FILE}")
