"""Local preview server for the Flutter web build.

* Serves ``frontend/build/web`` with SPA fallback (``/torrent/...`` -> index.html).
* Reverse-proxies ``/api/*`` and ``/health`` to the FastAPI backend on port 8000 so
  the same same-origin web bundle works both locally and behind Nginx in Docker.

Usage: python scripts/serve_web.py --port 8080
"""
from __future__ import annotations

import argparse
import http.client
import http.server
import json
import os
import urllib.parse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BACKEND_HOST = os.environ.get("CANSAYS_BACKEND_HOST", "127.0.0.1")
BACKEND_PORT = int(os.environ.get("CANSAYS_BACKEND_PORT", "8000"))

# Hop-by-hop headers must not be forwarded between the client and the backend.
_HOP_BY_HOP = {
    "connection",
    "keep-alive",
    "proxy-authenticate",
    "proxy-authorization",
    "te",
    "trailers",
    "transfer-encoding",
    "upgrade",
    # http.server already emits its own Server / Date headers.
    "server",
    "date",
}


class PreviewHandler(http.server.SimpleHTTPRequestHandler):
    protocol_version = "HTTP/1.0"

    def _is_api(self) -> bool:
        path = urllib.parse.urlsplit(self.path).path
        return path.startswith("/api/") or path == "/health" or path.startswith("/api?")

    def _send_gateway_error(self) -> None:
        """Send an ASCII-only JSON 502 before any response headers went out."""
        payload = json.dumps(
            {"error": {"code": "BACKEND_UNAVAILABLE", "message": "Backend service is unavailable"}}
        ).encode("ascii")
        try:
            self.send_response(502, "Bad Gateway")
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(payload)))
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            if self.command != "HEAD":
                self.wfile.write(payload)
                self.wfile.flush()
        except OSError:
            # The client disappeared before we could report the gateway error.
            pass

    def _proxy(self) -> None:
        conn: http.client.HTTPConnection | None = None
        headers_sent = False
        try:
            try:
                length = int(self.headers.get("Content-Length") or 0)
            except ValueError:
                length = 0
            try:
                body = self.rfile.read(length) if length > 0 else None
            except OSError:
                return  # client aborted while uploading the request body

            headers: dict[str, str] = {}
            for key, value in self.headers.items():
                if key.lower() in ("host", "accept-encoding", "proxy-connection", *_HOP_BY_HOP):
                    continue
                headers[key] = value
            headers["Host"] = f"{BACKEND_HOST}:{BACKEND_PORT}"
            headers["Accept-Encoding"] = "identity"
            headers["Connection"] = "close"
            forwarded = self.headers.get("X-Forwarded-For")
            headers["X-Forwarded-For"] = f"{forwarded}, 127.0.0.1" if forwarded else "127.0.0.1"

            conn = http.client.HTTPConnection(BACKEND_HOST, BACKEND_PORT, timeout=180)
            conn.request(self.command, self.path, body=body, headers=headers)
            response = conn.getresponse()

            self.send_response(response.status, response.reason)
            for key, value in response.getheaders():
                lower = key.lower()
                if lower in _HOP_BY_HOP or lower == "content-length":
                    continue
                # HTTP header values are latin-1; never let an odd upstream byte crash the proxy.
                safe_value = value.encode("latin-1", "replace").decode("latin-1")
                self.send_header(key, safe_value)
            upstream_length = response.getheader("Content-Length")
            if upstream_length is not None:
                self.send_header("Content-Length", upstream_length)
            self.send_header("Connection", "close")
            headers_sent = True  # from here on a second response is impossible
            self.end_headers()

            if self.command != "HEAD":
                while True:
                    chunk = response.read(65536)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    self.wfile.flush()
        except (OSError, http.client.HTTPException, ValueError):
            if headers_sent:
                # Streaming was already in progress: a browser abort (video seek,
                # navigating away, reloading) or an upstream ending early simply
                # terminates this response. There is nothing valid left to send
                # and this is normal, so do not print a traceback.
                return
            # Failure before any header was sent (backend down, refused, timeout):
            # report a clean ASCII-only 502 JSON response.
            self._send_gateway_error()
        finally:
            if conn is not None:
                try:
                    conn.close()
                except OSError:
                    pass

    def do_GET(self):  # noqa: N802
        if self._is_api():
            return self._proxy()
        translated = self.translate_path(self.path)
        if os.path.isfile(translated):
            return super().do_GET()
        raw_path = urllib.parse.urlsplit(self.path).path
        last = raw_path.rstrip("/").rsplit("/", 1)[-1]
        if "." in last:
            return super().do_GET()  # real 404 for missing static assets
        self.path = "/index.html"
        return super().do_GET()

    def do_HEAD(self):  # noqa: N802
        if self._is_api():
            return self._proxy()
        return super().do_HEAD()

    def do_POST(self):  # noqa: N802
        return self._proxy()

    def do_PATCH(self):  # noqa: N802
        return self._proxy()

    def do_PUT(self):  # noqa: N802
        return self._proxy()

    def do_DELETE(self):  # noqa: N802
        return self._proxy()

    def do_OPTIONS(self):  # noqa: N802
        return self._proxy()

    def log_message(self, fmt, *args):
        pass


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8080)
    parser.add_argument("--directory", default=str(ROOT / "frontend" / "build" / "web"))
    args = parser.parse_args()

    class Handler(PreviewHandler):
        def __init__(self, *a, **kw):
            super().__init__(*a, directory=args.directory, **kw)

    server = http.server.ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    print(f"Cansays preview: http://127.0.0.1:{args.port} -> {args.directory} (API -> http://{BACKEND_HOST}:{BACKEND_PORT})")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
