"""Seed a small, clearly-labelled demo catalog for UI previews and tests.

These entries use deterministic synthetic piece hashes (no real swarm), so the
UI marks them with a "Demo" badge. Real DHT-crawled entries appear alongside
them as the crawler discovers metadata. Run with::

    python -m app.scripts.seed_demo
"""
from __future__ import annotations

import hashlib
import math
import time
from datetime import timedelta

from app.core.config import settings
from app.core.database import SessionLocal, init_db
from app.core.timeutil import utcnow
from app.crawler.bencode import encode
from app.crawler.parser import parse_torrent_metadata
from app.models.torrent import Torrent
from app.services.ingest import store_parsed_torrent

MB = 1024 * 1024
GB = 1024 * MB


def _f(path: str, size_mb: float) -> tuple[str, int]:
    return path, int(size_mb * MB)


DEMO_ITEMS: list[dict] = [
    {
        "name": "Big Buck Bunny (2008) 1080p 60fps Open Movie",
        "comment": "Blender Foundation's open movie, released under Creative Commons. A demo catalog entry for the Cansays video streaming experience.",
        "category_hint": "video",
        "downloaded": 18420,
        "seeders": 236,
        "leechers": 41,
        "views": 52190,
        "age_hours": 4,
        "files": [
            _f("Big Buck Bunny (2008)/Big Buck Bunny 1080p60.mp4", 1512),
            _f("Big Buck Bunny (2008)/Behind the Scenes.mp4", 186),
            _f("Big Buck Bunny (2008)/Subtitles/en.srt", 0.09),
            _f("Big Buck Bunny (2008)/Subtitles/zh-Hans.srt", 0.08),
        ],
    },
    {
        "name": "Sintel (2010) 1080p Blender Open Movie",
        "comment": "A lone warrior searches for her dragon in this open fantasy short film. Demo catalog entry.",
        "downloaded": 12980,
        "seeders": 148,
        "leechers": 27,
        "views": 38740,
        "age_hours": 11,
        "files": [
            _f("Sintel (2010)/Sintel.1080p.mkv", 1177),
            _f("Sintel (2010)/Sintel.720p.mp4", 668),
            _f("Sintel (2010)/Concept Art/Sintel_Concept_01.jpg", 4.2),
            _f("Sintel (2010)/Concept Art/Sintel_Concept_02.jpg", 3.8),
        ],
    },
    {
        "name": "Tears of Steel (2012) 1080p Sci-Fi Open Movie",
        "comment": "Sci-fi visual effects showcase from the Blender Institute. Demo catalog entry.",
        "downloaded": 9650,
        "seeders": 97,
        "leechers": 19,
        "views": 27110,
        "age_hours": 19,
        "files": [
            _f("Tears of Steel (2012)/Tears.of.Steel.1080p.mp4", 1734),
            _f("Tears of Steel (2012)/VFX Breakdown.mp4", 212),
            _f("Tears of Steel (2012)/Soundtrack/tears_of_steel_ost.flac", 98),
        ],
    },
    {
        "name": "Elephants Dream (2006) 720p Open Movie",
        "comment": "The first Blender open movie, a surreal journey through a strange mechanical world. Demo catalog entry.",
        "downloaded": 7420,
        "seeders": 64,
        "leechers": 12,
        "views": 19830,
        "age_hours": 30,
        "files": [
            _f("Elephants Dream (2006)/Elephants.Dream.720p.mp4", 894),
            _f("Elephants Dream (2006)/Production Notes.pdf", 12),
        ],
    },
    {
        "name": "Spring (2019) 4K Cinematic Short Film",
        "comment": "A shepherd girl and her dog face ancient spirits to continue the cycle of life. 4K open movie. Demo catalog entry.",
        "downloaded": 6030,
        "seeders": 71,
        "leechers": 15,
        "views": 15460,
        "age_hours": 44,
        "files": [
            _f("Spring (2019)/Spring.2160p.mp4", 2268),
            _f("Spring (2019)/Spring.1080p.mp4", 812),
            _f("Spring (2019)/Artwork/spring_poster.png", 8.6),
        ],
    },
    {
        "name": "Python Crash Course Video Workshop (2025) 1080p",
        "comment": "A 24-part programming workshop covering Python fundamentals, FastAPI and Flutter basics. Demo catalog entry.",
        "downloaded": 11340,
        "seeders": 112,
        "leechers": 38,
        "views": 42100,
        "age_hours": 7,
        "files": [
            _f("Python Crash Course 2025/01 - Getting Started.mp4", 148),
            _f("Python Crash Course 2025/02 - Variables and Types.mp4", 176),
            _f("Python Crash Course 2025/03 - Control Flow.mp4", 201),
            _f("Python Crash Course 2025/04 - Functions and Modules.mp4", 232),
            _f("Python Crash Course 2025/05 - Building REST APIs.mp4", 318),
            _f("Python Crash Course 2025/06 - Flutter Frontend Basics.mp4", 296),
            _f("Python Crash Course 2025/Slides/course_slides.pdf", 34),
            _f("Python Crash Course 2025/Exercises/solutions.zip", 8.4),
        ],
    },
    {
        "name": "Free Music Collective - Ambient Study Sessions (FLAC)",
        "comment": "Twelve hours of royalty-free ambient music for focus and study, lossless FLAC. Demo catalog entry.",
        "downloaded": 8510,
        "seeders": 88,
        "leechers": 9,
        "views": 17650,
        "age_hours": 15,
        "files": [
            _f("Ambient Study Sessions/01 - Still Water.flac", 42),
            _f("Ambient Study Sessions/02 - Paper Lanterns.flac", 38),
            _f("Ambient Study Sessions/03 - Night Library.flac", 46),
            _f("Ambient Study Sessions/04 - Slow Morning.flac", 41),
            _f("Ambient Study Sessions/05 - Distant Rain.flac", 44),
            _f("Ambient Study Sessions/06 - Soft Focus.flac", 39),
            _f("Ambient Study Sessions/07 - Blue Hour.flac", 47),
            _f("Ambient Study Sessions/08 - Quiet Current.flac", 40),
            _f("Ambient Study Sessions/cover.jpg", 2.8),
        ],
    },
    {
        "name": "Jazz Classics Public Domain Collection (1950s, MP3 320kbps)",
        "comment": "Restored public-domain jazz recordings from the 1950s. Demo catalog entry.",
        "downloaded": 5240,
        "seeders": 53,
        "leechers": 8,
        "views": 12280,
        "age_hours": 55,
        "files": [
            _f("Jazz Classics 1950s/01 - Midnight Blue.mp3", 9.4),
            _f("Jazz Classics 1950s/02 - Coffee and Rain.mp3", 8.1),
            _f("Jazz Classics 1950s/03 - Uptown Stroll.mp3", 10.2),
            _f("Jazz Classics 1950s/04 - Velvet Evening.mp3", 9.8),
            _f("Jazz Classics 1950s/05 - Sunday Session.mp3", 11.4),
            _f("Jazz Classics 1950s/06 - Blue Note Lane.mp3", 8.9),
            _f("Jazz Classics 1950s/liner-notes.pdf", 3.1),
        ],
    },
    {
        "name": "Ubuntu 24.04 LTS Desktop amd64 (ISO)",
        "comment": "Long-term-support desktop Linux image with installer, documentation and checksums. Demo catalog entry.",
        "downloaded": 24600,
        "seeders": 312,
        "leechers": 66,
        "views": 61200,
        "age_hours": 2,
        "files": [
            _f("ubuntu-24.04-desktop-amd64.iso", 5960),
            _f("SHA256SUMS", 0.002),
            _f("README.txt", 0.004),
        ],
    },
    {
        "name": "Open Source Starter Handbook 2026 (PDF + EPUB)",
        "comment": "A practical guide to licensing, contributing and maintaining open source projects. Demo catalog entry.",
        "downloaded": 3920,
        "seeders": 41,
        "leechers": 5,
        "views": 9410,
        "age_hours": 26,
        "files": [
            _f("Open Source Starter Handbook 2026/OpenSourceStarterHandbook.pdf", 24.6),
            _f("Open Source Starter Handbook 2026/OpenSourceStarterHandbook.epub", 6.2),
            _f("Open Source Starter Handbook 2026/checklists/contribution-checklist.pdf", 1.4),
        ],
    },
    {
        "name": "World History Illustrated - Complete Collection (PDF)",
        "comment": "Three illustrated volumes covering ancient, medieval and modern history. Demo catalog entry.",
        "downloaded": 3110,
        "seeders": 29,
        "leechers": 4,
        "views": 7880,
        "age_hours": 37,
        "files": [
            _f("World History Illustrated/Vol 1 - Ancient World.pdf", 186),
            _f("World History Illustrated/Vol 2 - Medieval World.pdf", 214),
            _f("World History Illustrated/Vol 3 - Modern World.pdf", 238),
        ],
    },
    {
        "name": "Homebrew Games Collection Vol. 1 (GBA)",
        "comment": "A curated pack of open-source homebrew games for the Game Boy Advance. Demo catalog entry.",
        "downloaded": 4680,
        "seeders": 58,
        "leechers": 11,
        "views": 10220,
        "age_hours": 48,
        "files": [
            _f("Homebrew Games Vol 1/Pixel Dungeon.gba", 12.8),
            _f("Homebrew Games Vol 1/Star Runner.gba", 9.6),
            _f("Homebrew Games Vol 1/Tiny Tactics.gba", 14.2),
            _f("Homebrew Games Vol 1/README.txt", 0.01),
        ],
    },
    {
        "name": "NASA Earth Observatory Wallpapers 4K - 200 Images",
        "comment": "A 200-image 4K wallpaper pack of Earth observation photography. Demo catalog entry.",
        "downloaded": 2750,
        "seeders": 35,
        "leechers": 3,
        "views": 6980,
        "age_hours": 62,
        "files": [
            _f("Earth Observatory 4K/01-25/earth_001.jpg", 4.8),
            _f("Earth Observatory 4K/01-25/earth_002.jpg", 5.2),
            _f("Earth Observatory 4K/26-50/earth_026.jpg", 4.6),
            _f("Earth Observatory 4K/26-50/earth_027.jpg", 5.4),
            _f("Earth Observatory 4K/Information.txt", 0.01),
        ],
    },
    {
        "name": "Cansays Design Assets - Open Icon Pack (SVG, PNG)",
        "comment": "A clean open icon set and UI illustration pack for design prototyping. Demo catalog entry.",
        "downloaded": 1980,
        "seeders": 22,
        "leechers": 2,
        "views": 5310,
        "age_hours": 70,
        "files": [
            _f("Cansays Icon Pack/cansays-icons-svg.zip", 86),
            _f("Cansays Icon Pack/cansays-icons-png.zip", 142),
            _f("Cansays Icon Pack/LICENSE.txt", 0.01),
        ],
    },
]


def _build_demo_raw(item: dict, index: int, now) -> bytes:
    name = item["name"]
    files = item["files"]
    total = sum(size for _, size in files)
    if total >= 2 * GB:
        piece_length = 1024 * 1024
    elif total >= 256 * MB:
        piece_length = 512 * 1024
    else:
        piece_length = 256 * 1024
    piece_count = max(1, math.ceil(total / piece_length))
    slug = hashlib.sha1(f"{name}:{index}".encode()).hexdigest()[:12]
    pieces = b"".join(hashlib.sha1(f"cansays-demo::{slug}::{i}".encode()).digest() for i in range(piece_count))
    if len(files) == 1:
        info = {
            b"name": name.encode("utf-8"),
            b"length": files[0][1],
            b"piece length": piece_length,
            b"pieces": pieces,
        }
    else:
        info = {
            b"name": name.encode("utf-8"),
            b"files": [
                {
                    b"length": size,
                    b"path": [segment.encode("utf-8") for segment in path.split("/")],
                }
                for path, size in files
            ],
            b"piece length": piece_length,
            b"pieces": pieces,
        }
    trackers = settings.default_tracker_list
    creation = int((now - timedelta(hours=item["age_hours"])).timestamp()) - 86400 * (index + 3)
    outer = {
        b"info": info,
        b"announce": trackers[0].encode(),
        b"announce-list": [[tracker.encode()] for tracker in trackers],
        b"comment": item["comment"].encode("utf-8"),
        b"created by": b"Cansays Demo Catalog",
        b"creation date": creation,
    }
    return encode(outer)


def seed_demo_catalog() -> int:
    """Insert/refresh demo catalog entries. Idempotent; returns number of new rows."""
    init_db()
    now = utcnow()
    db = SessionLocal()
    inserted = 0
    try:
        for index, item in enumerate(DEMO_ITEMS):
            outer = _build_demo_raw(item, index, now)
            parsed = parse_torrent_metadata(outer)
            torrent, created = store_parsed_torrent(db, parsed, source="demo", replace=True)
            if created:
                inserted += 1
            torrent.source = "demo"
            torrent.seeders = int(item["seeders"])
            torrent.leechers = int(item["leechers"])
            torrent.download_count = int(item["downloaded"])
            torrent.view_count = int(item["views"])
            torrent.favorite_count = 0
            discovered = now - timedelta(hours=int(item["age_hours"]))
            torrent.discovered_at = discovered
            torrent.last_seen_at = now - timedelta(minutes=5 * (index + 1))
            torrent.updated_at = now
        db.commit()
    finally:
        db.close()
    return inserted


if __name__ == "__main__":
    import logging

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    started = time.time()
    count = seed_demo_catalog()
    print(f"Demo catalog ready: {count} new entries inserted in {time.time() - started:.2f}s")
