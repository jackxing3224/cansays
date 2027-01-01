from __future__ import annotations

from app.core.database import SessionLocal
from app.crawler.bencode import decode
from app.crawler.parser import parse_torrent_metadata
from app.services.ingest import store_parsed_torrent
from tests.helpers import build_torrent_metadata

API = "/api/v1"


def _insert(name: str, files: list[tuple[str, int]], **kwargs) -> str:
    torrent, raw_info, _ = build_torrent_metadata(name, files, **kwargs)
    parsed = parse_torrent_metadata(torrent)
    db = SessionLocal()
    try:
        stored, _ = store_parsed_torrent(db, parsed, source="dht")
        db.commit()
        return stored.info_hash
    finally:
        db.close()


def _seed_catalog() -> dict[str, str]:
    return {
        "video": _insert(
            "Python Tutorial 2026 1080p",
            [("Python Tutorial/lesson.mp4", 3_000_000), ("Python Tutorial/notes.pdf", 20_000)],
            piece_length=262144,
        ),
        "audio": _insert("Midnight Jazz FLAC", [("Midnight Jazz/track.flac", 900_000)], piece_length=262144),
        "document": _insert(
            "Python Handbook PDF", [("Python Handbook PDF/Python Handbook.pdf", 500_000)], piece_length=262144
        ),
        "image": _insert("Nature Wallpapers 4K", [("Nature Wallpapers/cover.jpg", 600_000)], piece_length=262144),
    }


def _auth_headers(client, email: str = "user@example.com") -> dict[str, str]:
    code = client.post(f"{API}/auth/send-code", json={"email": email, "purpose": "register"}).json()["dev_code"]
    response = client.post(
        f"{API}/auth/register",
        json={"email": email, "code": code, "password": "Passw0rd!23", "nickname": "User"},
    )
    assert response.status_code == 201, response.text
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def test_search_filter_sort_and_pagination(client):
    hashes = _seed_catalog()

    all_items = client.get(f"{API}/torrents").json()
    assert all_items["total"] == 4 and all_items["has_more"] is False

    search = client.get(f"{API}/torrents", params={"q": "python"}).json()
    assert search["total"] == 2
    names = {item["name"] for item in search["items"]}
    assert names == {"Python Tutorial 2026 1080p", "Python Handbook PDF"}
    # multi-word query is AND
    assert client.get(f"{API}/torrents", params={"q": "python handbook"}).json()["total"] == 1
    # case-insensitive
    assert client.get(f"{API}/torrents", params={"q": "PYTHON"}).json()["total"] == 2
    # LIKE wildcards in user input are treated literally
    assert client.get(f"{API}/torrents", params={"q": "%"}).json()["total"] == 0
    # exact info hash lookup
    by_hash = client.get(f"{API}/torrents", params={"q": hashes["audio"]}).json()
    assert by_hash["total"] == 1 and by_hash["items"][0]["name"] == "Midnight Jazz FLAC"

    videos = client.get(f"{API}/torrents", params={"category": "video"}).json()
    assert videos["total"] == 1 and videos["items"][0]["is_video"] is True
    assert videos["items"][0]["can_stream"] is True
    assert videos["items"][0]["magnet"].startswith("magnet:?xt=urn:btih:")
    assert client.get(f"{API}/torrents", params={"category": "nonsense"}).status_code == 400
    assert client.get(f"{API}/torrents", params={"sort": "bogus"}).status_code == 400

    largest = client.get(f"{API}/torrents", params={"sort": "largest"}).json()["items"]
    assert largest[0]["size_bytes"] == 3_020_000
    smallest = client.get(f"{API}/torrents", params={"sort": "smallest"}).json()["items"]
    assert smallest[0]["size_bytes"] == 500_000

    page1 = client.get(f"{API}/torrents", params={"page": 1, "page_size": 3}).json()
    page2 = client.get(f"{API}/torrents", params={"page": 2, "page_size": 3}).json()
    assert len(page1["items"]) == 3 and page1["has_more"] is True
    assert len(page2["items"]) == 1 and page2["has_more"] is False


def test_detail_download_and_meta(client):
    hashes = _seed_catalog()
    detail = client.get(f"{API}/torrents/{hashes['video']}")
    assert detail.status_code == 200
    data = detail.json()
    assert data["name"] == "Python Tutorial 2026 1080p"
    assert data["category"] == "video"
    assert data["primary_file_index"] == 0
    assert len(data["files"]) == 2
    assert data["files"][0]["is_video"] is True
    assert data["view_count"] == 1
    assert data["is_favorite"] is False
    assert data["trackers"]
    assert client.get(f"{API}/torrents/{hashes['video']}").json()["view_count"] == 2

    assert client.get(f"{API}/torrents/{'0' * 40}").status_code == 404
    assert client.get(f"{API}/torrents/not-a-hash").status_code == 404

    files = client.get(f"{API}/torrents/{hashes['video']}/files").json()
    assert [f["file_index"] for f in files] == [0, 1]

    torrent_file = client.get(f"{API}/torrents/{hashes['video']}/torrent")
    assert torrent_file.status_code == 200
    assert torrent_file.headers["content-type"].startswith("application/x-bittorrent")
    assert "attachment" in torrent_file.headers["content-disposition"]
    parsed_torrent = decode(torrent_file.content)
    assert b"info" in parsed_torrent and b"announce" in parsed_torrent
    assert client.get(f"{API}/torrents/{hashes['video']}").json()["download_count"] == 1

    stats = client.get(f"{API}/stats").json()
    assert stats["total_torrents"] == 4
    assert stats["video_torrents"] == 1
    assert stats["total_files"] == 5
    categories = {item["name"]: item["count"] for item in client.get(f"{API}/categories").json()}
    assert categories["video"] == 1 and categories["audio"] == 1 and categories["game"] == 0
    assert stats["crawler"]["running"] is False


def test_favorites_and_history_require_auth_and_work(client):
    hashes = _seed_catalog()
    video = hashes["video"]

    assert client.get(f"{API}/favorites").status_code == 401
    assert client.post(f"{API}/favorites/{video}").status_code == 401
    headers = _auth_headers(client)

    added = client.post(f"{API}/favorites/{video}", headers=headers)
    assert added.status_code == 200 and added.json() == {"is_favorite": True, "favorite_count": 1}
    added_again = client.post(f"{API}/favorites/{video}", headers=headers)
    assert added_again.json()["favorite_count"] == 1

    favorites = client.get(f"{API}/favorites", headers=headers).json()
    assert favorites["total"] == 1 and favorites["items"][0]["torrent"]["info_hash"] == video
    assert client.get(f"{API}/torrents/{video}", headers=headers).json()["is_favorite"] is True

    # history is recorded for view, track and torrent download
    client.post(f"{API}/torrents/{video}/track", headers=headers, json={"action": "magnet"})
    history = client.get(f"{API}/history", headers=headers).json()
    actions = {item["action"] for item in history["items"]}
    assert {"view", "magnet"}.issubset(actions)
    me = client.get(f"{API}/auth/me", headers=headers).json()
    assert me["favorite_count"] == 1 and me["history_count"] >= 2

    removed = client.delete(f"{API}/favorites/{video}", headers=headers)
    assert removed.json() == {"is_favorite": False, "favorite_count": 0}
    assert client.get(f"{API}/favorites", headers=headers).json()["total"] == 0

    cleared = client.delete(f"{API}/history", headers=headers)
    assert cleared.status_code == 200
    assert client.get(f"{API}/history", headers=headers).json()["total"] == 0
