from __future__ import annotations

import hashlib

from app.core.config import settings
from app.core.database import SessionLocal
from app.crawler.parser import parse_torrent_metadata
from app.services.ingest import store_parsed_torrent
from app.services.native_stream import NativeStreamSession, TorrentLayout
from tests.helpers import FakeSeeder, build_torrent_metadata

API = "/api/v1"


def _sample_content(size: int = 100_000) -> bytes:
    return bytes((index * 131 + 17) % 256 for index in range(size))


def _insert_video(name: str, content: bytes, piece_length: int = 16384) -> tuple[str, bytes, bytes]:
    torrent, raw_info, _ = build_torrent_metadata(name, [("Video/clip.mp4", content)], piece_length=piece_length)
    parsed = parse_torrent_metadata(torrent)
    db = SessionLocal()
    try:
        stored, _ = store_parsed_torrent(db, parsed, source="dht")
        db.commit()
        return stored.info_hash, raw_info, torrent
    finally:
        db.close()


def test_native_session_downloads_and_serves_ranges(tmp_path):
    content = _sample_content()
    torrent, raw_info, _ = build_torrent_metadata("Stream Test", [("Video/clip.mp4", content)], piece_length=16384)
    parsed = parse_torrent_metadata(torrent)
    layout = TorrentLayout.from_raw_info(parsed.info_hash, parsed.raw_info, None)
    seeder = FakeSeeder(content, 16384)
    seeder.start()
    session = None
    try:
        session = NativeStreamSession(
            layout,
            0,
            tmp_path,
            extra_peers=[("127.0.0.1", seeder.port)],
            piece_wait_timeout=10,
            piece_timeout=10,
            idle_timeout=30,
        )
        session.wait_ready(0, timeout=10)
        streamed = b"".join(session.iter_range(0, len(content)))
        assert streamed == content
        assert seeder.requests_served > 0

        middle = b"".join(session.iter_range(24_000, 30_000))
        assert middle == content[24_000:54_000]

        tail = b"".join(session.iter_range(len(content) - 4_000, 4_000))
        assert tail == content[-4_000:]

        status = session.status()
        assert status["engine"] == "native"
        assert status["progress"] == 1.0
        assert status["total_bytes"] == len(content)
        assert status["state"] == "ready"
    finally:
        if session is not None:
            session.stop()
            session.join()
        seeder.stop()


def test_stream_api_range_requests_and_errors(client):
    content = _sample_content(80_000)
    info_hash, _, _ = _insert_video("API Stream Test", content)
    # Add a second, non-video file entry check via a separate document torrent.
    doc_torrent, _, _ = build_torrent_metadata("Guide PDF", [("Guide.pdf", 12_000)], piece_length=16384)
    doc_parsed = parse_torrent_metadata(doc_torrent)
    db = SessionLocal()
    try:
        doc_stored, _ = store_parsed_torrent(db, doc_parsed, source="dht")
        db.commit()
        doc_hash = doc_stored.info_hash
    finally:
        db.close()

    seeder = FakeSeeder(content, 16384)
    seeder.start()
    settings.stream_extra_peers = f"127.0.0.1:{seeder.port}"
    settings.stream_piece_wait_timeout = 8
    try:
        prepared = client.post(f"{API}/stream/{info_hash}/0/prepare", params={"offset": 0})
        assert prepared.status_code == 200, prepared.text
        prepared_body = prepared.json()
        assert prepared_body["state"] in ("ready", "downloading")
        assert prepared_body["total_bytes"] == len(content)
        assert prepared_body["file_name"] == "Video/clip.mp4"

        partial = client.get(f"{API}/stream/{info_hash}/0", headers={"Range": "bytes=0-19999"})
        assert partial.status_code == 206, partial.text
        assert partial.headers["content-range"] == f"bytes 0-19999/{len(content)}"
        assert partial.headers["accept-ranges"] == "bytes"
        assert partial.headers["content-length"] == "20000"
        assert partial.headers["content-type"].startswith("video/mp4")
        assert partial.content == content[:20_000]

        suffix = client.get(f"{API}/stream/{info_hash}/0", headers={"Range": "bytes=-4096"})
        assert suffix.status_code == 206
        assert suffix.headers["content-range"] == f"bytes {len(content) - 4096}-{len(content) - 1}/{len(content)}"
        assert suffix.content == content[-4096:]

        full = client.get(f"{API}/stream/{info_hash}/0")
        assert full.status_code == 200 and full.content == content
        assert full.headers["accept-ranges"] == "bytes"

        bad_range = client.get(f"{API}/stream/{info_hash}/0", headers={"Range": "bytes=9999999-"})
        assert bad_range.status_code == 416
        assert bad_range.headers["content-range"] == f"bytes */{len(content)}"
        assert bad_range.json()["error"]["code"] == "RANGE_NOT_SATISFIABLE"

        status = client.get(f"{API}/stream/{info_hash}/0/status")
        assert status.status_code == 200
        body = status.json()
        assert body["engine"] == "native"
        assert body["state"] == "ready"
        assert body["progress"] == 1.0
        assert body["total_bytes"] == len(content)
        assert body["file_name"] == "Video/clip.mp4"

        # Non-video torrents and missing files are rejected cleanly.
        assert client.get(f"{API}/stream/{doc_hash}/0").status_code == 400
        assert client.get(f"{API}/stream/{info_hash}/9").status_code == 404
        assert client.get(f"{API}/stream/{'f' * 40}/0").status_code == 404
    finally:
        seeder.stop()
        settings.stream_extra_peers = ""
        settings.stream_piece_wait_timeout = 20


def test_direct_file_download_endpoints(client):
    content = _sample_content(60_000)
    info_hash, _, _ = _insert_video("Direct Download Test", content)
    doc_torrent, _, _ = build_torrent_metadata(
        "Docs Pack",
        [("Docs/guide.pdf", 9_000), ("Docs/notes.txt", 1_500)],
        piece_length=16384,
    )
    doc_parsed = parse_torrent_metadata(doc_torrent)
    db = SessionLocal()
    try:
        doc_stored, _ = store_parsed_torrent(db, doc_parsed, source="dht")
        db.commit()
        doc_hash = doc_stored.info_hash
    finally:
        db.close()

    seeder = FakeSeeder(content, 16384)
    seeder.start()
    settings.stream_extra_peers = f"127.0.0.1:{seeder.port}"
    settings.stream_piece_wait_timeout = 8
    try:
        full = client.get(f"{API}/download/{info_hash}/0")
        assert full.status_code == 200, full.text
        assert full.content == content
        assert full.headers["content-type"].startswith("video/mp4")
        assert full.headers["accept-ranges"] == "bytes"
        assert "attachment" in full.headers["content-disposition"]
        assert "clip.mp4" in full.headers["content-disposition"]

        partial = client.get(f"{API}/download/{info_hash}/0", headers={"Range": "bytes=1000-9999"})
        assert partial.status_code == 206
        assert partial.headers["content-range"] == f"bytes 1000-9999/{len(content)}"
        assert partial.headers["content-length"] == "9000"
        assert partial.content == content[1000:10000]

        # Omitting the file index falls back to the primary (video) file.
        primary = client.get(f"{API}/download/{info_hash}")
        assert primary.status_code == 200 and primary.content == content

        missing = client.get(f"{API}/download/{info_hash}/9")
        assert missing.status_code == 404
        assert missing.json()["error"]["code"] == "FILE_NOT_FOUND"
        assert client.get(f"{API}/download/{'f' * 40}/0").status_code == 404

        # Non-video torrents are downloadable too (they just need real peers).
        settings.stream_piece_wait_timeout = 1
        doc_by_index = client.get(f"{API}/download/{doc_hash}/0")
        assert doc_by_index.status_code == 504
        assert doc_by_index.json()["error"]["code"] == "STREAM_TIMEOUT"
        doc_largest = client.get(f"{API}/download/{doc_hash}")
        assert doc_largest.status_code == 504
    finally:
        seeder.stop()
        settings.stream_extra_peers = ""
        settings.stream_piece_wait_timeout = 20


def test_audio_streaming(client):
    # Byte payloads make the piece hashes match the content served by FakeSeeder.
    content = _sample_content(48_000)
    torrent_bytes, _, _ = build_torrent_metadata(
        "Audio Album",
        [("Audio/song.mp3", content)],
        piece_length=16384,
    )
    parsed = parse_torrent_metadata(torrent_bytes)
    assert parsed.category == "audio" and parsed.is_video is False
    db = SessionLocal()
    try:
        stored, _ = store_parsed_torrent(db, parsed, source="dht")
        db.commit()
        audio_hash = stored.info_hash
    finally:
        db.close()

    seeder = FakeSeeder(content, 16384)
    seeder.start()
    settings.stream_extra_peers = f"127.0.0.1:{seeder.port}"
    settings.stream_piece_wait_timeout = 8
    try:
        prepared = client.post(f"{API}/stream/{audio_hash}/0/prepare")
        assert prepared.status_code == 200, prepared.text
        assert prepared.json()["file_name"] == "Audio/song.mp3"
        assert prepared.json()["state"] in ("ready", "downloading")

        partial = client.get(f"{API}/stream/{audio_hash}/0", headers={"Range": "bytes=0-19999"})
        assert partial.status_code == 206, partial.text
        assert partial.headers["content-range"] == f"bytes 0-19999/{len(content)}"
        assert partial.headers["content-type"].startswith("audio/mpeg")
        assert partial.content == content[:20_000]

        full = client.get(f"{API}/stream/{audio_hash}/0")
        assert full.status_code == 200 and full.content == content

        status = client.get(f"{API}/stream/{audio_hash}/0/status")
        assert status.status_code == 200
        assert status.json()["state"] == "ready"
        assert status.json()["file_name"] == "Audio/song.mp3"
    finally:
        seeder.stop()
        settings.stream_extra_peers = ""
        settings.stream_piece_wait_timeout = 20


def test_stream_api_times_out_without_peers(client):
    content = _sample_content(40_000)
    info_hash, _, _ = _insert_video("No Peers Video", content)
    settings.stream_extra_peers = ""
    settings.stream_piece_wait_timeout = 1
    try:
        response = client.get(f"{API}/stream/{info_hash}/0")
        assert response.status_code == 504
        assert response.json()["error"]["code"] == "STREAM_TIMEOUT"
    finally:
        settings.stream_piece_wait_timeout = 20
