"""Torrent metadata helpers: file classification, magnet links, .torrent builder."""
from __future__ import annotations

import time
from typing import Any, Iterable
from urllib.parse import quote

from app.core.config import settings
from app.crawler.bencode import decode, encode

CATEGORIES = ["video", "audio", "image", "software", "game", "document", "archive", "other"]

VIDEO_EXTENSIONS = {
    "mp4", "mkv", "avi", "mov", "wmv", "flv", "webm", "m4v", "mpg", "mpeg", "ts", "m2ts",
    "rmvb", "rm", "3gp", "vob", "ogv", "mts", "asf", "divx", "f4v",
}
AUDIO_EXTENSIONS = {"mp3", "flac", "wav", "aac", "ogg", "m4a", "wma", "ape", "opus", "alac", "aiff", "dsf"}
IMAGE_EXTENSIONS = {"jpg", "jpeg", "png", "gif", "bmp", "webp", "tiff", "tif", "svg", "psd", "heic", "raw", "cr2", "nef"}
SOFTWARE_EXTENSIONS = {
    "exe", "msi", "dmg", "pkg", "deb", "rpm", "apk", "ipa", "appimage", "bat", "cmd", "sh",
    "iso", "img", "bin", "run", "msix", "cab",
}
GAME_EXTENSIONS = {"nsp", "xci", "nca", "cia", "3ds", "nds", "gba", "nes", "sfc", "wbfs", "wad", "rom", "vpk"}
DOCUMENT_EXTENSIONS = {
    "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "epub", "mobi", "azw3",
    "cbz", "cbr", "djvu", "rtf", "odt", "ods", "csv", "chm", "html",
}
ARCHIVE_EXTENSIONS = {"zip", "rar", "7z", "tar", "gz", "bz2", "xz", "tgz", "zst", "lz4", "arj"}

_EXTENSION_CATEGORY: dict[str, str] = {}
for _category, _exts in (
    ("video", VIDEO_EXTENSIONS),
    ("audio", AUDIO_EXTENSIONS),
    ("image", IMAGE_EXTENSIONS),
    ("software", SOFTWARE_EXTENSIONS),
    ("game", GAME_EXTENSIONS),
    ("document", DOCUMENT_EXTENSIONS),
    ("archive", ARCHIVE_EXTENSIONS),
):
    for _ext in _exts:
        _EXTENSION_CATEGORY.setdefault(_ext, _category)


def get_extension(path: str) -> str:
    name = (path or "").replace("\\", "/").rsplit("/", 1)[-1]
    if "." not in name:
        return ""
    ext = name.rsplit(".", 1)[-1].strip().lower()
    if 0 < len(ext) <= 12 and ext.isalnum():
        return ext
    return ""


def get_category(extension: str) -> str:
    return _EXTENSION_CATEGORY.get((extension or "").lower(), "other")


def is_video_extension(extension: str) -> bool:
    return (extension or "").lower() in VIDEO_EXTENSIONS


def normalize_info_hash(value: str) -> str:
    return (value or "").strip().lower()


def merge_trackers(trackers: Iterable[str] | None, *, include_defaults: bool = True) -> list[str]:
    result: list[str] = []
    seen: set[str] = set()
    for item in trackers or []:
        if not isinstance(item, str):
            continue
        item = item.strip()
        if not item or len(item) > 512:
            continue
        if not item.lower().startswith(("http://", "https://", "udp://", "wss://")):
            continue
        if item not in seen:
            seen.add(item)
            result.append(item)
    if include_defaults:
        for item in settings.default_tracker_list:
            if item not in seen:
                seen.add(item)
                result.append(item)
    return result[:20]


def build_magnet(info_hash: str, name: str, trackers: Iterable[str] | None = None) -> str:
    """Create a magnet URI. Display name and tracker URLs are percent-encoded."""
    parts = [f"xt=urn:btih:{normalize_info_hash(info_hash)}", f"dn={quote(name or 'torrent', safe='')}"]
    for tracker in merge_trackers(trackers, include_defaults=False):
        parts.append(f"tr={quote(tracker, safe='')}")
    return "magnet:?" + "&".join(parts)


def build_torrent_blob(
    raw_info: bytes,
    trackers: Iterable[str] | None,
    *,
    comment: str | None = None,
    created_by: str | None = None,
    publisher: str | None = None,
) -> bytes:
    """Wrap a raw bencoded info dictionary into a valid .torrent file."""
    info = decode(raw_info)
    merged = merge_trackers(trackers, include_defaults=True)
    torrent: dict[str, Any] = {
        "info": info,
        "creation date": int(time.time()),
        "created by": created_by or "Cansays",
    }
    if merged:
        torrent["announce"] = merged[0]
        torrent["announce-list"] = [[tracker] for tracker in merged]
    if comment:
        torrent["comment"] = comment[:400]
    if publisher:
        torrent["publisher"] = publisher[:200]
    return encode(torrent)


def analyze_files(files: list[dict[str, Any]]) -> dict[str, Any]:
    """Classify a normalized file list [{path,length,file_index}].

    Returns extension/category/is_video/primary_file_index/size_bytes/file_count and
    per-file extension/is_video flags merged into copies of the file dicts.
    """
    normalized: list[dict[str, Any]] = []
    for position, item in enumerate(files):
        path = str(item.get("path") or item.get("name") or "unnamed").replace("\\", "/")[:1000]
        try:
            length = max(0, int(item.get("length") or item.get("size") or 0))
        except (TypeError, ValueError):
            length = 0
        file_index = int(item.get("file_index", position))
        ext = get_extension(path)
        normalized.append(
            {
                "file_index": file_index,
                "path": path,
                "size_bytes": length,
                "extension": ext,
                "is_video": is_video_extension(ext),
            }
        )

    if not normalized:
        return {
            "files": [],
            "size_bytes": 0,
            "file_count": 0,
            "extension": "",
            "category": "other",
            "is_video": False,
            "primary_file_index": None,
        }

    video_files = [f for f in normalized if f["is_video"]]
    candidates = [f for f in normalized if not f["path"].split("/")[-1].startswith("_")] or normalized
    largest = max(candidates, key=lambda f: f["size_bytes"])
    primary_video = max(video_files, key=lambda f: f["size_bytes"]) if video_files else None
    extension = primary_video["extension"] if primary_video else largest["extension"]
    category = "video" if primary_video else get_category(largest["extension"])
    return {
        "files": normalized,
        "size_bytes": sum(f["size_bytes"] for f in normalized),
        "file_count": len(normalized),
        "extension": extension,
        "category": category,
        "is_video": primary_video is not None,
        "primary_file_index": primary_video["file_index"] if primary_video else None,
    }
