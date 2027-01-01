"""Video streaming and direct file download API with HTTP Range support."""
from __future__ import annotations

import re
from urllib.parse import quote

from fastapi import APIRouter, Depends, Query, Request
from fastapi.responses import StreamingResponse
from sqlalchemy.orm import Session

from app.core.database import get_db
from app.core.errors import APIError
from app.schemas.torrent import StreamStatusOut
from app.services.stream_manager import StreamTarget, stream_manager

router = APIRouter(prefix="/stream", tags=["stream"])
download_router = APIRouter(prefix="/download", tags=["download"])

_MEDIA_TYPES = {
    "mp4": "video/mp4",
    "m4v": "video/mp4",
    "webm": "video/webm",
    "mkv": "video/x-matroska",
    "mov": "video/quicktime",
    "avi": "video/x-msvideo",
    "ts": "video/mp2t",
    "m2ts": "video/mp2t",
    "mts": "video/mp2t",
    "mpg": "video/mpeg",
    "mpeg": "video/mpeg",
    "wmv": "video/x-ms-wmv",
    "flv": "video/x-flv",
    "3gp": "video/3gpp",
    "ogv": "video/ogg",
    # Audio (played through the same Range streaming pipeline)
    "mp3": "audio/mpeg",
    "m4a": "audio/mp4",
    "m4b": "audio/mp4",
    "aac": "audio/aac",
    "flac": "audio/flac",
    "wav": "audio/wav",
    "ogg": "audio/ogg",
    "oga": "audio/ogg",
    "opus": "audio/ogg",
    "aiff": "audio/aiff",
    "aif": "audio/aiff",
}


def _media_type(file_name: str) -> str:
    ext = file_name.rsplit(".", 1)[-1].lower() if "." in file_name else ""
    return _MEDIA_TYPES.get(ext, "application/octet-stream")


def _parse_range(header: str | None, size: int) -> tuple[int, int, bool] | None:
    """Parse a single-range ``Range`` header. Returns (start, end_inclusive, partial)."""
    if not header:
        return 0, size - 1, False
    header = header.strip()
    if not header.lower().startswith("bytes="):
        return None
    spec = header[6:].split(",", 1)[0].strip()
    if "-" not in spec:
        return None
    start_text, _, end_text = spec.partition("-")
    try:
        if start_text == "":
            suffix = int(end_text)
            if suffix <= 0:
                return None
            start = max(0, size - suffix)
            end = size - 1
        else:
            start = int(start_text)
            end = int(end_text) if end_text else size - 1
    except ValueError:
        return None
    if start < 0 or start >= size:
        return None
    end = min(end, size - 1)
    if end < start:
        return None
    return start, end, True


@router.get("/{info_hash}/{file_index}/status", response_model=StreamStatusOut)
def stream_status(info_hash: str, file_index: int, db: Session = Depends(get_db)):
    return stream_manager.status(db, info_hash, file_index)


@router.post("/{info_hash}/{file_index}/prepare", response_model=StreamStatusOut)
def prepare_stream(
    info_hash: str,
    file_index: int,
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
):
    """Start (or reuse) a stream session and wait until the first piece is cached.

    The player calls this before attaching a <video> element so that slow peer
    discovery produces a clean status/error instead of a stalled media request.
    """
    if stream_manager.engine_name == "disabled":
        raise APIError(503, "STREAM_DISABLED", "Video streaming is disabled on this server")
    target = stream_manager.resolve_target(db, info_hash, file_index, kind="media")
    session = stream_manager.get_session(target)
    stream_manager.wait_ready(session, min(offset, target.file_size - 1))
    return stream_manager.status(db, info_hash, file_index)


@router.get("/{info_hash}/{file_index}")
def stream_video(
    info_hash: str,
    file_index: int,
    request: Request,
    db: Session = Depends(get_db),
):
    if stream_manager.engine_name == "disabled":
        raise APIError(503, "STREAM_DISABLED", "Video streaming is disabled on this server")

    target = stream_manager.resolve_target(db, info_hash, file_index, kind="media")
    size = target.file_size
    parsed = _parse_range(request.headers.get("range"), size)
    if parsed is None:
        raise APIError(
            416,
            "RANGE_NOT_SATISFIABLE",
            "Requested byte range is not satisfiable",
            headers={"Content-Range": f"bytes */{size}", "Accept-Ranges": "bytes"},
        )
    start, end, partial = parsed
    length = end - start + 1

    session = stream_manager.get_session(target)
    stream_manager.wait_ready(session, start)

    headers = {
        "Accept-Ranges": "bytes",
        "Content-Length": str(length),
        "Cache-Control": "no-store",
        "Content-Disposition": "inline",
        "Access-Control-Expose-Headers": "Content-Range, Accept-Ranges, Content-Length",
        "X-Content-Type-Options": "nosniff",
    }
    if partial:
        headers["Content-Range"] = f"bytes {start}-{end}/{size}"

    return StreamingResponse(
        session.iter_range(start, length),
        status_code=206 if partial else 200,
        media_type=_media_type(target.file_name),
        headers=headers,
    )


# ------------------------------------------------------------- direct download
def _attachment_disposition(file_name: str) -> str:
    basename = file_name.replace("\\", "/").rsplit("/", 1)[-1] or "download.bin"
    ascii_name = re.sub(r"[^A-Za-z0-9._-]+", "_", basename).strip("._-")[:80] or "download.bin"
    return f"attachment; filename=\"{ascii_name}\"; filename*=UTF-8''{quote(basename)}"


def _open_download_session(
    info_hash: str,
    file_index: int | None,
    request: Request,
    db: Session,
):
    if stream_manager.engine_name == "disabled":
        raise APIError(503, "STREAM_DISABLED", "File downloading is disabled on this server")
    target = stream_manager.resolve_target(db, info_hash, file_index, kind="any")
    size = target.file_size
    parsed = _parse_range(request.headers.get("range"), size)
    if parsed is None:
        raise APIError(
            416,
            "RANGE_NOT_SATISFIABLE",
            "Requested byte range is not satisfiable",
            headers={"Content-Range": f"bytes */{size}", "Accept-Ranges": "bytes"},
        )
    start, end, partial = parsed
    length = end - start + 1
    session = stream_manager.get_session(target)
    stream_manager.wait_ready(session, start)
    return target, session, start, end, partial, length


def _download_response(
    target: StreamTarget,
    session,
    start: int,
    end: int,
    partial: bool,
    length: int,
) -> StreamingResponse:
    size = target.file_size
    headers = {
        "Accept-Ranges": "bytes",
        "Content-Length": str(length),
        "Cache-Control": "no-store",
        "Content-Disposition": _attachment_disposition(target.file_name),
        "Access-Control-Expose-Headers": "Content-Range, Accept-Ranges, Content-Length, Content-Disposition",
        "X-Content-Type-Options": "nosniff",
    }
    if partial:
        headers["Content-Range"] = f"bytes {start}-{end}/{size}"
    return StreamingResponse(
        session.iter_range(start, length),
        status_code=206 if partial else 200,
        media_type=_media_type(target.file_name),
        headers=headers,
    )


@download_router.get("/{info_hash}/{file_index}")
def download_file(
    info_hash: str,
    file_index: int,
    request: Request,
    db: Session = Depends(get_db),
):
    target, session, start, end, partial, length = _open_download_session(
        info_hash, file_index, request, db
    )
    return _download_response(target, session, start, end, partial, length)


@download_router.get("/{info_hash}")
def download_primary_file(
    info_hash: str,
    request: Request,
    db: Session = Depends(get_db),
):
    """One-click download: primary video file, otherwise the largest file."""
    target, session, start, end, partial, length = _open_download_session(
        info_hash, None, request, db
    )
    return _download_response(target, session, start, end, partial, length)
